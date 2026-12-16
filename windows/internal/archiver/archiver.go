// Package archiver creates a ZIP archive whose entries are encrypted with
// ZipCrypto, in a form that Windows Explorer ("Extract all") accepts.
//
// Layout rules (identical on macOS and Windows builds):
//   - one selected item  -> "<name without extension>.zip"
//   - several items      -> "Archív.zip"
//   - the archive is created next to the first selected item; an existing
//     file is never overwritten ("name 2.zip", "name 3.zip", ...).
//
// Every entry is written with known sizes and CRC (no data descriptor), so the
// ZipCrypto check byte is the high byte of the CRC, exactly as Explorer
// expects. To know the compressed size up front, each file is compressed into
// a temporary file first.
package archiver

import (
	"compress/flate"
	"crypto/rand"
	"errors"
	"fmt"
	"hash/crc32"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"sort"
	"strings"

	"archive/zip"

	"zipsheslom/internal/zipcrypto"
)

// MaxFileSize is the largest single file accepted (3.98 GiB). The limit keeps
// every entry within classic (non-Zip64) ZIP size fields.
const MaxFileSize = 4075 << 20

const flagEncrypted = 0x1

// ValidatePassword reports a user-facing problem with the password, or nil.
func ValidatePassword(pw string) error {
	if pw == "" {
		return errors.New("Zadajte heslo.")
	}
	for _, r := range pw {
		if r < 0x20 || r > 0x7e {
			return errors.New("Použite heslo bez diakritiky a emoji.")
		}
	}
	return nil
}

type entry struct {
	path string // absolute path on disk
	name string // slash separated name inside the archive
	info fs.FileInfo
}

// Collect expands the selected items into archive entries.
func Collect(items []string) ([]entry, error) {
	var out []entry
	seen := map[string]string{}
	var add func(path, name string) error
	add = func(path, name string) error {
		info, err := os.Lstat(path)
		if err != nil {
			return fmt.Errorf("Nedá sa čítať %s", path)
		}
		key := strings.ToLower(name)
		if prev, dup := seen[key]; dup {
			return fmt.Errorf("Vo Windowse by sa opakoval názov %s (%s)", name, prev)
		}
		seen[key] = path
		switch {
		case info.IsDir():
			out = append(out, entry{path, name + "/", info})
			children, err := os.ReadDir(path)
			if err != nil {
				return fmt.Errorf("Nedá sa čítať %s", path)
			}
			sort.Slice(children, func(i, j int) bool { return children[i].Name() < children[j].Name() })
			for _, c := range children {
				if skipName(c.Name()) {
					continue
				}
				if err := add(filepath.Join(path, c.Name()), name+"/"+c.Name()); err != nil {
					return err
				}
			}
		case info.Mode().IsRegular():
			out = append(out, entry{path, name, info})
		default:
			return fmt.Errorf("Nepodporovaný odkaz alebo špeciálny súbor %s", path)
		}
		return nil
	}

	if len(items) == 0 {
		return nil, errors.New("Výber neobsahuje súbory na zašifrovanie.")
	}
	for _, it := range items {
		abs, err := filepath.Abs(it)
		if err != nil {
			return nil, err
		}
		if filepath.Dir(abs) == abs {
			return nil, errors.New("Vyberte priečinok namiesto celého disku.")
		}
		if err := add(abs, filepath.Base(abs)); err != nil {
			return nil, err
		}
	}
	files := 0
	for _, e := range out {
		if !e.info.IsDir() {
			files++
		}
	}
	if files == 0 {
		return nil, errors.New("Výber neobsahuje súbory na zašifrovanie.")
	}
	return out, nil
}

func skipName(n string) bool {
	return n == ".DS_Store"
}

// ArchiveBase returns the file name (without ".zip") for a selection.
func ArchiveBase(items []string) string {
	if len(items) == 1 {
		b := filepath.Base(items[0])
		if ext := filepath.Ext(b); ext != "" && ext != b {
			b = strings.TrimSuffix(b, ext)
		}
		b = strings.TrimRightFunc(b, func(r rune) bool { return r == ' ' || r == '.' })
		if b != "" {
			return b
		}
	}
	return "Archív"
}

// Create writes the encrypted archive and returns its path. On any error the
// partially written archive is removed.
func Create(items []string, password string) (string, error) {
	if err := ValidatePassword(password); err != nil {
		return "", err
	}
	entries, err := Collect(items)
	if err != nil {
		return "", err
	}
	dir := filepath.Dir(mustAbs(items[0]))
	out, path, err := createUnique(dir, ArchiveBase(items))
	if err != nil {
		return "", fmt.Errorf("V priečinku sa nedá vytvoriť ZIP. %v", err)
	}
	ok := false
	defer func() {
		if !ok {
			out.Close()
			os.Remove(path)
		}
	}()

	zw := zip.NewWriter(out)
	for _, e := range entries {
		if e.path == path {
			continue // never pack the archive itself
		}
		if e.info.IsDir() {
			h := &zip.FileHeader{Name: e.name, Method: zip.Store}
			h.Modified = e.info.ModTime()
			h.SetMode(fs.ModeDir | 0o755)
			if _, err := zw.CreateHeader(h); err != nil {
				return "", writeErr(err)
			}
			continue
		}
		if err := addFile(zw, e, password); err != nil {
			return "", err
		}
	}
	if err := zw.Close(); err != nil {
		return "", writeErr(err)
	}
	if err := out.Close(); err != nil {
		return "", writeErr(err)
	}
	ok = true
	return path, nil
}

func mustAbs(p string) string {
	a, err := filepath.Abs(p)
	if err != nil {
		return p
	}
	return a
}

func writeErr(err error) error {
	return fmt.Errorf("Zápis zlyhal. Skontrolujte voľné miesto. (%v)", err)
}

func createUnique(dir, base string) (*os.File, string, error) {
	for n := 1; ; n++ {
		name := base + ".zip"
		if n > 1 {
			name = fmt.Sprintf("%s %d.zip", base, n)
		}
		p := filepath.Join(dir, name)
		f, err := os.OpenFile(p, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0o644)
		if err == nil {
			return f, p, nil
		}
		if !errors.Is(err, fs.ErrExist) {
			return nil, "", err
		}
	}
}

func addFile(zw *zip.Writer, e entry, password string) error {
	size := e.info.Size()
	if size > MaxFileSize {
		return fmt.Errorf("Súbor je príliš veľký pre tento typ ZIP %s", e.path)
	}
	changed := fmt.Errorf("Chyba čítania alebo zmena súboru %s", e.path)

	h := &zip.FileHeader{Name: e.name, Method: zip.Store, Modified: e.info.ModTime()}
	h.SetMode(0o644)
	h.UncompressedSize64 = uint64(size)

	// Empty files carry nothing to protect; store them plainly.
	if size == 0 {
		h.CRC32 = 0
		w, err := zw.CreateRaw(h)
		if err != nil {
			return writeErr(err)
		}
		_ = w
		return nil
	}

	// Pass 1: CRC-32 of the current content.
	src, err := os.Open(e.path)
	if err != nil {
		return fmt.Errorf("Nedá sa čítať %s", e.path)
	}
	defer src.Close()
	crc := crc32.NewIEEE()
	n, err := io.Copy(crc, src)
	if err != nil || n != size {
		return changed
	}
	sum := crc.Sum32()

	// Pass 2: deflate into a temporary file to learn the compressed size.
	tmp, err := os.CreateTemp(filepath.Dir(e.path), ".zip-*.tmp")
	if err != nil {
		tmp, err = os.CreateTemp("", ".zip-*.tmp")
		if err != nil {
			return writeErr(err)
		}
	}
	defer func() { tmp.Close(); os.Remove(tmp.Name()) }()
	if _, err := src.Seek(0, io.SeekStart); err != nil {
		return changed
	}
	fw, err := flate.NewWriter(tmp, flate.DefaultCompression)
	if err != nil {
		return writeErr(err)
	}
	crc2 := crc32.NewIEEE()
	n, err = io.Copy(io.MultiWriter(fw, crc2), src)
	if err != nil || n != size || crc2.Sum32() != sum {
		return changed
	}
	if err := fw.Close(); err != nil {
		return writeErr(err)
	}
	deflated, err := tmp.Seek(0, io.SeekCurrent)
	if err != nil {
		return writeErr(err)
	}

	var payload io.Reader
	var payloadLen int64
	if deflated < size {
		h.Method = zip.Deflate
		if _, err := tmp.Seek(0, io.SeekStart); err != nil {
			return writeErr(err)
		}
		payload, payloadLen = tmp, deflated
	} else {
		h.Method = zip.Store
		if _, err := src.Seek(0, io.SeekStart); err != nil {
			return changed
		}
		payload, payloadLen = src, size
	}

	h.CRC32 = sum
	h.Flags |= flagEncrypted
	h.CompressedSize64 = uint64(payloadLen) + zipcrypto.HeaderLen
	w, err := zw.CreateRaw(h)
	if err != nil {
		return writeErr(err)
	}
	c := zipcrypto.New([]byte(password))
	hdr, err := c.EncryptedHeader(rand.Reader, sum)
	if err != nil {
		return writeErr(err)
	}
	if _, err := w.Write(hdr[:]); err != nil {
		return writeErr(err)
	}
	buf := make([]byte, 64<<10)
	var written int64
	for {
		m, rerr := payload.Read(buf)
		if m > 0 {
			c.Encrypt(buf[:m], buf[:m])
			if _, err := w.Write(buf[:m]); err != nil {
				return writeErr(err)
			}
			written += int64(m)
		}
		if rerr == io.EOF {
			break
		}
		if rerr != nil {
			return changed
		}
	}
	if written != payloadLen {
		return changed
	}
	return nil
}
