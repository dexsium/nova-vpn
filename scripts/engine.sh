#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../packages/engine"
version=$(go list -m -f '{{.Version}}' golang.org/x/mobile)
go install golang.org/x/mobile/cmd/gomobile@"$version" golang.org/x/mobile/cmd/gobind@"$version"
export PATH="$(go env GOPATH)/bin:$PATH"
gomobile bind -target=ios/arm64 -iosversion=16.0 -trimpath -ldflags="-s -w" -o ../../ios/Control.xcframework ./control
gomobile bind -target=ios/arm64 -iosversion=16.0 -trimpath -ldflags="-s -w" -o ../../ios/Engine.xcframework .
find ../../ios/Engine.xcframework -name '*.h' -exec grep -E 'EngineStart|EngineTunnel' {} +
