package main

import (
	"os"
	"runtime"
)

func syncDirectory(dir string) error {
	// The service runs on Linux. Windows does not support fsync for directories.
	if runtime.GOOS == "windows" {
		return nil
	}
	d, err := os.Open(dir)
	if err != nil {
		return err
	}
	defer d.Close()
	return d.Sync()
}
