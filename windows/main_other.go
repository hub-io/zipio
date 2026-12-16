//go:build !windows

// On non-Windows systems the program is only a small command line front end to
// the archiver. It exists so the shared code can be exercised during
// development (and in CI on every OS); the real product is the Windows GUI.
package main

import (
	"fmt"
	"os"
)

import "zipsheslom/internal/archiver"

func main() {
	if len(os.Args) < 4 || os.Args[1] != "-p" {
		fmt.Fprintln(os.Stderr, "usage: zipsheslom -p PASSWORD FILE...   (version "+version+")")
		os.Exit(2)
	}
	path, err := archiver.Create(os.Args[3:], os.Args[2])
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	fmt.Println(path)
}
