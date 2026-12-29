#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
tools="$ANDROID_HOME/build-tools/35.0.0"
sdk="$ANDROID_HOME/platforms/android-35/android.jar"
mkdir -p build/smoke/{classes,dex}
"$tools/aapt2" link -I "$sdk" --manifest ui/AndroidManifest.xml -o build/smoke/runner.zip
javac -encoding UTF-8 --release 8 -cp "$sdk":build/classes:build/classes.jar:build/zxing.jar -d build/smoke/classes ui/Smoke.java ui/VpnCase.java
jar cf build/smoke/tests.jar -C build/smoke/classes .
"$tools/d8" --release --min-api 29 --lib "$sdk" --classpath build/app.jar --classpath build/classes.jar --classpath build/zxing.jar --output build/smoke/dex build/smoke/tests.jar
(cd build/smoke/dex; zip -q ../runner.zip classes*.dex)
"$tools/zipalign" -f 4 build/smoke/runner.zip build/smoke/runner.apk
# Disposable CI-only certificate. The user's permanent Android key stays on Windows.
keytool -genkeypair -storetype PKCS12 -keystore build/smoke/test-only.p12 -storepass testonly -alias smoke -keyalg RSA -keysize 2048 -dname "CN=Nova disposable test" -validity 2
"$tools/apksigner" sign --ks build/smoke/test-only.p12 --ks-pass pass:testonly --out build/smoke/app.apk build/NovaVPN-v*.apk
"$tools/apksigner" sign --ks build/smoke/test-only.p12 --ks-pass pass:testonly build/smoke/runner.apk
mkdir -p build/probe/{classes,dex}
"$tools/aapt2" link -I "$sdk" --manifest ui/ProbeManifest.xml -o build/probe/base.zip
javac -encoding UTF-8 --release 8 -cp "$sdk" -d build/probe/classes ui/Probe.java
jar cf build/probe/tests.jar -C build/probe/classes .
"$tools/d8" --release --min-api 29 --lib "$sdk" --output build/probe/dex build/probe/tests.jar
(cd build/probe/dex; zip -q ../base.zip classes*.dex)
"$tools/zipalign" -f 4 build/probe/base.zip build/probe/probe.apk
"$tools/apksigner" sign --ks build/smoke/test-only.p12 --ks-pass pass:testonly build/probe/probe.apk
