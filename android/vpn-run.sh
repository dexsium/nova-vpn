#!/usr/bin/env bash
set -euo pipefail
adb install --no-incremental android/build/smoke/app.apk
adb install --no-incremental android/build/smoke/runner.apk
adb shell pm grant io.github.dexsium.novavpn android.permission.POST_NOTIFICATIONS
adb install --no-incremental android/build/probe/probe.apk
adb shell appops set io.github.dexsium.novavpn ACTIVATE_VPN allow
android/build/fixture >android/build/fixture.log 2>&1 &
fixture=$!
trap 'adb logcat -d > android/build/vpn-logcat.txt; adb shell dumpsys connectivity > android/build/vpn-connectivity.txt; kill "$fixture" 2>/dev/null || true' EXIT
for i in {1..30}; do
  if curl --fail -s http://127.0.0.1:18090/count; then break; fi
  sleep 1
done
# The normal UI instrumentation deliberately closes its app after completion.
# Each service test is driven separately and the probe has a different UID.
key=$(awk '/^NOVA_FIXTURE_PUBLIC_KEY / {print $2}' android/build/fixture.log)
cert=$(awk '/^NOVA_FIXTURE_ROOT_CERT / {print $2}' android/build/fixture.log)
test -n "$key"
test -n "$cert"
failed=0
for transport in tcp ws xhttp reality hysteria hysteria-obfs; do
 for shape in uri json-dns; do
  report="android/build/vpn-$transport-$shape.txt"
  adb shell am instrument -w -e transport "$transport" -e shape "$shape" -e key "$key" -e cert "$cert" io.github.dexsium.novavpn.uitest/io.github.dexsium.novavpn.VpnCase | tee "$report"
  if ! grep -q NOVA_VPN_READY "$report" || ! grep -q NOVA_TUN_DATA_PASS "$report"; then failed=1; fi
 done
done
exit "$failed"
