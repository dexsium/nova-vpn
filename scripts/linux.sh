#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../server"
mkdir -p ../.cache/bin
for arch in amd64 arm64; do
 CGO_ENABLED=0 GOOS=linux GOARCH=$arch go build -buildvcs=false -trimpath -o "../.cache/bin/nova-$arch" .
 (cd ../.cache/bin && sha256sum "nova-$arch" > "nova-$arch.sha256")
done
