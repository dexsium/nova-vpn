#!/usr/bin/env bash
set -euo pipefail
adb install -r --no-incremental android/build/smoke/app.apk
adb install -r --no-incremental android/build/smoke/runner.apk
# Isolate visual/login fixtures from the preceding VPN integration fixtures.
# This is the disposable emulator package, never a user's installed app.
adb shell pm clear io.github.dexsium.novavpn
adb shell pm grant io.github.dexsium.novavpn android.permission.POST_NOTIFICATIONS
# Exercise the row's spring animation rather than forcing instant ValueAnimators.
adb shell settings put global animator_duration_scale 1
adb logcat -c
adb shell am instrument -w io.github.dexsium.novavpn.uitest/io.github.dexsium.novavpn.Smoke | tee android/build/ui-result.txt
mkdir -p android/build/screenshots
adb pull /sdcard/Android/data/io.github.dexsium.novavpn/files/smoke/. android/build/screenshots/ || true
adb logcat -d -s AndroidRuntime:E > android/build/ui-crashes.txt
grep -q 'NOVA_UI_PASS' android/build/ui-result.txt
! grep -q 'FATAL EXCEPTION' android/build/ui-crashes.txt
