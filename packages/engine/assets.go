package engine

import (
	"os"
	"path/filepath"
	"sync"
)

var assetLocation struct {
	sync.Mutex
	path string
}

// ConfigureAssets accepts the containing app's private, verified data directory.
// Subscription JSON cannot supply a path; its external-file references remain
// rejected by the importer. Configure once before starting cores or pings.
func ConfigureAssets(path string) bool {
	root, err := filepath.Abs(path)
	if err != nil {
		return false
	}
	assetLocation.Lock()
	defer assetLocation.Unlock()
	if assetLocation.path != "" {
		return assetLocation.path == root
	}
	for _, name := range []string{"geoip.dat", "geosite.dat"} {
		st, e := os.Stat(filepath.Join(root, name))
		if e != nil || !st.Mode().IsRegular() || st.Size() < 1 || st.Size() > 32<<20 {
			return false
		}
	}
	if os.Setenv("XRAY_LOCATION_ASSET", root) != nil {
		return false
	}
	assetLocation.path = root
	return true
}
