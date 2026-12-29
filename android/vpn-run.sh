#!/usr/bin/env bash
set -euo pipefail
adb install android/build/probe/probe.apk
adb shell appops set io.github.dexsium.novavpn ACTIVATE_VPN allow
(cd packages/engine; go build -o ../../android/build/fixture ../../android/ui/fixture.go)
android/build/fixture >android/build/fixture.log 2>&1 &
fixture=$!
trap 'kill "$fixture" 2>/dev/null || true' EXIT
for i in {1..30}; do
  if curl --fail -s http://127.0.0.1:18090/count; then break; fi
  sleep 1
done
# The normal UI instrumentation deliberately closes its app after completion.
# Each service test is driven separately and the probe has a different UID.
for transport in tcp ws xhttp; do
  adb shell am instrument -w -e transport "$transport" io.github.dexsium.novavpn.uitest/io.github.dexsium.novavpn.VpnCase | tee "android/build/vpn-$transport.txt"
  grep -q NOVA_VPN_READY "android/build/vpn-$transport.txt"
  grep -q NOVA_TUN_DATA_PASS "android/build/vpn-$transport.txt"
done
