#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
tools="$ANDROID_HOME/build-tools/35.0.0"
sdk="$ANDROID_HOME/platforms/android-35/android.jar"
version=$(tr -d '\r\n' < version.txt)
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
output=$(printf "build/NovaVPN-v%s-b%03d.apk" "$version" "$GITHUB_RUN_NUMBER")
mkdir -p build/{classes,gen,dex,lib/arm64-v8a}
abi="${NOVA_ANDROID_ABI:-arm64-v8a}"
mkdir -p "build/lib/$abi"
python3 geodata.py
python3 assets.py
curl --fail --retry 3 -sS https://repo.maven.apache.org/maven2/com/google/zxing/core/3.5.3/core-3.5.3.jar -o build/zxing.jar
echo '8d8064c1636fdaef7189dd9055c7d59950a8940a12f2293956446ec3c109fd82  build/zxing.jar' | sha256sum -c
"$tools/aapt2" compile --dir res -o build/res.zip
"$tools/aapt2" link -I "$sdk" --manifest AndroidManifest.xml --version-code "$GITHUB_RUN_NUMBER" --version-name "$version" --java build/gen -A build/assets -o build/base.zip build/res.zip
javac -encoding UTF-8 --release 8 -cp "$sdk":build/classes.jar:build/zxing.jar -d build/classes $(find src build/gen -name '*.java')
jar cf build/app.jar -C build/classes .
curl --fail --retry 3 -sS https://repo.maven.apache.org/maven2/org/json/json/20240303/json-20240303.jar -o build/json.jar
echo '3cf6cd6892e32e2b4c1c39e0f52f5248a2f5b37646fdfbb79a66b46b618414ed  build/json.jar' | sha256sum -c
javac -encoding UTF-8 -cp build/classes:build/json.jar:"$sdk" -d build/tests tests/Checks.java tests/SubscriptionChecks.java
java -ea -cp build/tests:build/classes:build/json.jar:"$sdk" io.github.dexsium.novavpn.Checks
"$tools/d8" --release --min-api 29 --lib "$sdk" --output build/dex build/classes.jar build/app.jar build/zxing.jar
cp "build/jni/$abi/libgojni.so" "build/lib/$abi/"
(cd build; zip -q -0 base.zip "lib/$abi/libgojni.so"; cd dex; zip -q ../base.zip classes*.dex)
"$tools/zipalign" -P 16 -f 4 build/base.zip "$output"
"$tools/zipalign" -c -P 16 4 "$output"
"$tools/aapt" dump badging "$output" | grep -E '^(package:|native-code:|sdkVersion|launchable-activity:)'
unzip -tq "$output"
sha256sum "$output"
