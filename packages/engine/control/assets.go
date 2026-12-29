package control

import engine "nova.local/engine"

// ConfigureAssets supplies the app's bundled routing data before proxy pings.
func ConfigureAssets(path string) bool { return engine.ConfigureAssets(path) }
