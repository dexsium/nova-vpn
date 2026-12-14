// Build offline defaults from a checked-out Jeton revision. No network at runtime.
package main

import (
	"crypto/sha1"
	"encoding/json"
	"fmt"
	"nova.local/engine/internal/policy"
	"os"
	"path/filepath"
)

func source(kind, name, hash string) []string {
	raw, e := os.ReadFile(filepath.Join(os.Args[1], name))
	if e != nil {
		panic(e)
	}
	sum := sha1.New()
	fmt.Fprintf(sum, "blob %d%c", len(raw), 0)
	sum.Write(raw)
	if fmt.Sprintf("%x", sum.Sum(nil)) != hash {
		panic("Jeton source revision mismatch")
	}
	result := policy.Parse(kind, string(raw), nil)
	fmt.Println(kind, len(result.Values), "unique,", result.Duplicates, "duplicates,", len(result.Issues), "invalid")
	if len(result.Issues) != 0 {
		panic(result.Issues)
	}
	return result.Values
}
func main() {
	seed := struct {
		policy.Snapshot
		Source, Commit string
		Files          []string
	}{policy.Snapshot{Version: 1, Domains: source("domains", "Domain Whitelist-20260614.txt", "146fe08004569caf02108c8a4055609f3d8f91eb"),
		IPs: source("ips", "Collection common IP list 260909.txt", "04e897060c3f687e469cd6b77f21accec8b2d4b0")},
		"https://github.com/xwillam437-cloud/Domain-IP-Whitelist-Address-JetonTech", "8701c89a9df7e7af1c44f16c01296b05f6b55a8a", []string{"Domain Whitelist-20260614.txt", "Collection common IP list 260909.txt"}}
	data, err := json.MarshalIndent(seed, "", "  ")
	if err != nil {
		panic(err)
	}
	if _, err = policy.Compile(data); err != nil {
		panic(err)
	}
	if err = os.WriteFile(os.Args[2], append(data, '\n'), 0644); err != nil {
		panic(err)
	}
}
