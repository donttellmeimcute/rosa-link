#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# This test owns a disposable emulator on a hosted Linux runner. Never use a physical device.
set -euo pipefail
[[ "${GITHUB_ACTIONS:-}" == true && "${RUNNER_ENVIRONMENT:-}" == github-hosted ]]
[[ "${1:-}" =~ ^(24|36)$ ]]
[[ "$APK" =~ ^RosaLink-([0-9]+\.[0-9]+\.[0-9]+)-([0-9]+)\.apk$ ]]
version="${BASH_REMATCH[1]}"
build="${BASH_REMATCH[2]}"
tools="$ANDROID_HOME/build-tools/36.0.0"
package=com.donttellmeimcute.rosalink
export PATH="$ANDROID_HOME/platform-tools:$ANDROID_HOME/cmdline-tools/latest/bin:$PATH"
export ANDROID_SERIAL=emulator-5554
mkdir -p smoke
expected="$(sha256sum "$APK")"
test "$expected" = "$(cat "$APK.sha256")"
echo "$expected"
"$tools/apksigner" verify --verbose --print-certs "$APK" > "$RUNNER_TEMP/signature.txt"
grep -Fx 'Number of signers: 1' "$RUNNER_TEMP/signature.txt"
grep -Fx "Signer #1 certificate SHA-256 digest: $(cat tool/android_cert.sha256)" "$RUNNER_TEMP/signature.txt"
"$tools/aapt" dump badging "$APK" > "$RUNNER_TEMP/manifest.txt"
grep -F "package: name='$package' versionCode='$build' versionName='$version'" "$RUNNER_TEMP/manifest.txt"

image="system-images;android-$1;default;x86_64"
if [[ ! -r /dev/kvm || ! -w /dev/kvm ]]; then
  sudo setfacl -m "u:$(id -un):rw" /dev/kvm
fi
sdkmanager --install emulator "$image" > "$RUNNER_TEMP/sdk.log"
# Keep the manager and the emulator on the same disposable AVD directory.
export ANDROID_AVD_HOME="$RUNNER_TEMP/avd"
mkdir -p "$ANDROID_AVD_HOME"
folder="$ANDROID_AVD_HOME/rosacheck.avd"
echo no | avdmanager create avd --name rosacheck --package "$image" --device pixel_2 --path "$folder" --force
test -s "$folder/config.ini"
if [[ ! -s "$ANDROID_AVD_HOME/rosacheck.ini" ]]; then
  printf 'avd.ini.encoding=UTF-8\npath=%s\ntarget=android-%s\n' "$folder" "$1" > "$ANDROID_AVD_HOME/rosacheck.ini"
fi
"$ANDROID_HOME/emulator/emulator" -list-avds | grep -Fx rosacheck
adb start-server
"$ANDROID_HOME/emulator/emulator" -avd rosacheck -port 5554 -accel on -no-snapshot \
  -no-boot-anim -no-window -gpu swiftshader -no-audio -camera-front none -camera-back none \
  > "$RUNNER_TEMP/avd.log" 2>&1 &
pid=$!
finish() {
  if [[ "$?" -ne 0 ]]; then
    tail -40 "$RUNNER_TEMP/avd.log" || true
    timeout 5 adb logcat -b crash -d -t 40 || true
  fi
  timeout 12 adb emu kill || true
}
trap finish EXIT
for i in {1..120}; do
  kill -0 "$pid" || exit 1
  if ! timeout 4 adb wait-for-device; then continue; fi
  if [[ "$(adb shell getprop sys.boot_completed | tr -d '\r')" == 1 ]]; then break; fi
  sleep 2
done
test "$(adb shell getprop sys.boot_completed | tr -d '\r')" = 1
test "$(adb shell getprop ro.build.version.sdk | tr -d '\r')" = "$1"
adb shell input keyevent 82
adb install "$APK"
adb shell pm path "$package"
adb logcat -c
for launch in 1 2; do
  adb shell am force-stop "$package"
  adb shell am start -W -n "$package/radio.rosa.rosa_link.MainActivity" | tee "$RUNNER_TEMP/launch.txt"
  grep -F 'Status: ok' "$RUNNER_TEMP/launch.txt"
  sleep 5
  for i in {1..5}; do
    adb shell uiautomator dump /sdcard/rosa.xml
    adb exec-out cat /sdcard/rosa.xml > "$RUNNER_TEMP/view.xml"
    if grep -Fq 'Enlaza tu Radtel' "$RUNNER_TEMP/view.xml"; then break; fi
    sleep 2
  done
  adb exec-out screencap -p > "smoke/launch-$launch.png"
  adb shell pidof "$package"
  grep -Fq 'Enlaza tu Radtel' "$RUNNER_TEMP/view.xml"
  grep -Fq 'Buscar por Bluetooth' "$RUNNER_TEMP/view.xml"
  echo "API $1 launch $launch reached the pairing page."
done
adb logcat -b crash -d > "$RUNNER_TEMP/crash.log"
if grep -Fq "$package" "$RUNNER_TEMP/crash.log"; then exit 1; fi
