package archiver

import (
	"bytes"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

func write(t *testing.T, p string, data []byte) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(p, data, 0o644); err != nil {
		t.Fatal(err)
	}
}

func TestPasswordValidation(t *testing.T) {
	for _, pw := range []string{"", "héslo", "abc😀"} {
		if ValidatePassword(pw) == nil {
			t.Errorf("%q should be rejected", pw)
		}
	}
	if err := ValidatePassword("Abc 123!"); err != nil {
		t.Error(err)
	}
}

func TestNaming(t *testing.T) {
	if got := ArchiveBase([]string{"/x/report.docx"}); got != "report" {
		t.Error(got)
	}
	if got := ArchiveBase([]string{"/x/folder"}); got != "folder" {
		t.Error(got)
	}
	if got := ArchiveBase([]string{"/x/a", "/x/b"}); got != "Archív" {
		t.Error(got)
	}
}

// Round trip through the system "unzip" (Info-ZIP), which implements ZipCrypto
// independently of this code base.
func TestCreateAndExtractWithUnzip(t *testing.T) {
	if _, err := exec.LookPath("unzip"); err != nil {
		t.Skip("unzip not available")
	}
	dir := t.TempDir()
	big := bytes.Repeat([]byte("compressible data "), 50000)
	rnd := make([]byte, 5000)
	for i := range rnd {
		rnd[i] = byte(i*7919 + i>>3)
	}
	write(t, filepath.Join(dir, "src", "docs", "big.txt"), big)
	write(t, filepath.Join(dir, "src", "docs", "ľščť.txt"), []byte("diakritika v názve"))
	write(t, filepath.Join(dir, "src", "empty.bin"), nil)
	write(t, filepath.Join(dir, "src", "rnd.bin"), rnd)
	write(t, filepath.Join(dir, "src", "tiny.txt"), []byte("x"))
	write(t, filepath.Join(dir, "single.txt"), []byte("single"))

	zp, err := Create([]string{filepath.Join(dir, "src"), filepath.Join(dir, "single.txt")}, "Tajne Heslo 1")
	if err != nil {
		t.Fatal(err)
	}
	if filepath.Base(zp) != "Archív.zip" {
		t.Fatal(zp)
	}
	// Second run must not overwrite.
	zp2, err := Create([]string{filepath.Join(dir, "src"), filepath.Join(dir, "single.txt")}, "x")
	if err != nil || filepath.Base(zp2) != "Archív 2.zip" {
		t.Fatal(zp2, err)
	}

	// Wrong password must fail, right password must succeed.
	out := filepath.Join(dir, "out")
	if err := exec.Command("unzip", "-qq", "-P", "wrong", zp, "-d", out).Run(); err == nil {
		t.Fatal("unzip accepted wrong password")
	}
	os.RemoveAll(out)
	if b, err := exec.Command("unzip", "-qq", "-P", "Tajne Heslo 1", zp, "-d", out).CombinedOutput(); err != nil {
		t.Fatalf("unzip: %v\n%s", err, b)
	}
	check := func(rel string, want []byte) {
		got, err := os.ReadFile(filepath.Join(out, rel))
		if err != nil || !bytes.Equal(got, want) {
			t.Errorf("%s mismatch (err=%v)", rel, err)
		}
	}
	check("src/docs/big.txt", big)
	check("src/docs/ľščť.txt", []byte("diakritika v názve"))
	check("src/empty.bin", nil)
	check("src/rnd.bin", rnd)
	check("src/tiny.txt", []byte("x"))
	check("single.txt", []byte("single"))

	for _, tool := range [][]string{{"7zz", "t", "-pTajne Heslo 1", zp}, {"bsdtar", "-tf", zp, "--passphrase", "Tajne Heslo 1"}} {
		if _, err := exec.LookPath(tool[0]); err != nil {
			continue
		}
		if b, err := exec.Command(tool[0], tool[1:]...).CombinedOutput(); err != nil {
			t.Errorf("%s: %v\n%s", tool[0], err, b)
		}
	}
	if b, err := exec.Command("unzip", "-tqq", "-P", "Tajne Heslo 1", zp).CombinedOutput(); err != nil {
		t.Fatalf("unzip -t: %v\n%s", err, strings.TrimSpace(string(b)))
	}
}

func TestRejectsSymlinkAndEmptySelection(t *testing.T) {
	dir := t.TempDir()
	write(t, filepath.Join(dir, "a.txt"), []byte("a"))
	if err := os.Symlink(filepath.Join(dir, "a.txt"), filepath.Join(dir, "link")); err != nil {
		t.Skip("symlinks unavailable")
	}
	if _, err := Create([]string{filepath.Join(dir, "link")}, "pw"); err == nil {
		t.Error("symlink accepted")
	}
	if err := os.Mkdir(filepath.Join(dir, "empty"), 0o755); err != nil {
		t.Fatal(err)
	}
	if _, err := Create([]string{filepath.Join(dir, "empty")}, "pw"); err == nil {
		t.Error("folder without files accepted")
	}
}
