#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../packages/engine"
out="$(cd ../../android && pwd)"
mkdir -p "$out/build"
version=$(go list -m -f '{{.Version}}' golang.org/x/mobile)
go install golang.org/x/mobile/cmd/gomobile@"$version" golang.org/x/mobile/cmd/gobind@"$version"
export PATH="$(go env GOPATH)/bin:$PATH"
traced="$(python3 trace_xray.py)"
cd "$traced"
go test -tags novatrace -timeout 120s github.com/xtls/xray-core/transport/internet/websocket
go test -tags novatrace -timeout 120s ./...
cp "$out/bridge_android.go" .
if [[ "${NOVA_ANDROID_TARGET:-android/arm64}" == 'android/amd64' ]]; then
  cp "$out/test_bridge.go" fixture_bridge.go
fi
# anet uses the Android zone cache to enumerate network interfaces on Android 11+.
gomobile bind -target="${NOVA_ANDROID_TARGET:-android/arm64}" -androidapi=28 -tags=novatrace -trimpath -ldflags="-s -w -checklinkname=0" -o "$out/build/core.aar" . ./control
