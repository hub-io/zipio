package main

import (
	"errors"
	"fmt"
	"io"
	"io/fs"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"syscall"
	"unsafe"
)

const (
	appTitle    = "ZIPio"
	sendToName  = "ZIPio.exe"
	csidlSendTo = 0x0009
)

func main() {
	args := os.Args[1:]
	if len(args) == 1 && (args[0] == "--version" || args[0] == "-v") {
		messageBox(0, appTitle+" "+version, appTitle, mbOK|mbIconInformation)
		return
	}
	if len(args) == 0 {
		install()
		return
	}
	path, err := runZipDialog(args)
	switch {
	case err != nil:
		messageBox(0, "ZIP sa nepodarilo vytvoriť.\n\n"+err.Error(), appTitle, mbOK|mbIconError)
		os.Exit(1)
	case path == "":
		// cancelled
	default:
		messageBox(0, "ZIP bol vytvorený.\n\n"+path+
			"\n\nV Prieskumníkovi kliknite na ZIP pravým tlačidlom a zvoľte Extrahovať všetko."+
			"\nZipCrypto poskytuje len slabú ochranu. Názvy súborov sú viditeľné aj bez hesla.",
			appTitle, mbOK|mbIconInformation)
		revealInExplorer(path)
	}
}

func revealInExplorer(path string) {
	cmd := exec.Command("explorer.exe")
	cmd.SysProcAttr = &syscall.SysProcAttr{CmdLine: `explorer.exe /select,"` + path + `"`}
	_ = cmd.Start()
}

func sendToDir() (string, error) {
	buf := make([]uint16, 260)
	r, _, _ := pSHGetFolderW.Call(0, csidlSendTo, 0, 0, uintptr(unsafe.Pointer(&buf[0])))
	if r != 0 {
		return "", fmt.Errorf("SHGetFolderPath: 0x%x", r)
	}
	return syscall.UTF16ToString(buf), nil
}

// install copies this executable into the user's SendTo folder, which makes it
// appear under "Show more options -> Send to".
func install() {
	self, err := os.Executable()
	if err != nil {
		fail(err)
		return
	}
	if strings.EqualFold(filepath.Base(self), sendToName) {
		messageBox(0, "Select files or folders in File Explorer, right-click, then choose Show more options → Send to → ZIP with password.",
			appTitle+" "+version, mbOK|mbIconInformation)
		return
	}
	if messageBox(0, "Add ZIP with password to the Send to menu for your account?",
		appTitle+" "+version, mbYesNo|mbIconQuestion) != idYes {
		return
	}
	dir, err := sendToDir()
	if err != nil {
		fail(err)
		return
	}
	target := filepath.Join(dir, sendToName)
	if err := copyExclusive(self, target); err != nil {
		if errors.Is(err, fs.ErrExist) {
			messageBox(0, "ZIP with password already exists in Send to. Existing file was left unchanged.", appTitle, mbOK|mbIconInformation)
			return
		}
		fail(err)
		return
	}
	messageBox(0, "Done. Select files or folders in File Explorer, right-click, then choose Show more options → Send to → ZIP with password.",
		appTitle, mbOK|mbIconInformation)
}

func copyExclusive(src, dst string) error {
	in, err := os.Open(src)
	if err != nil {
		return err
	}
	defer in.Close()
	out, err := os.OpenFile(dst, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0o755)
	if err != nil {
		return err
	}
	if _, err := io.Copy(out, in); err != nil {
		out.Close()
		os.Remove(dst)
		return err
	}
	return out.Close()
}

func fail(err error) {
	messageBox(0, err.Error(), appTitle, mbOK|mbIconError)
}
