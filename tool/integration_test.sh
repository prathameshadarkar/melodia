#!/bin/sh
# Runs the on-device integration test without putting the real app at risk.
#
# Why this script exists: when a device test ends, `flutter test` stops the
# app and, by default, uninstalls it. It decides which app that is before it
# builds, from the project, so it would remove com.example.melodia and every
# saved melody with it. Never run `flutter test integration_test` or
# `flutter drive` by hand on a phone that has your Melodia data.
#
# What this script does instead:
#   1. builds the test as a separate app, com.example.melodia.itest, by
#      setting a Gradle property that android/app/build.gradle.kts reads;
#   2. checks the built APK really has that id, and stops if it doesn't;
#   3. runs the test with --no-uninstall, so Flutter removes nothing;
#   4. removes only com.example.melodia.itest afterwards, by name.
#
#   tool/integration_test.sh [device-id]
set -eu
cd "$(dirname "$0")/.."

TEST_ID="com.example.melodia.itest"
DEVICE="${1:-}"
SDK="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
ADB="$SDK/platform-tools/adb"
AAPT="$(ls "$SDK"/build-tools/*/aapt2 2>/dev/null | sort | tail -1)"

# The test drives the real screen, so the phone has to be awake and unlocked.
if [ -n "$DEVICE" ]; then SERIAL="-s $DEVICE"; else SERIAL=""; fi
# shellcheck disable=SC2086
if "$ADB" $SERIAL shell dumpsys window 2>/dev/null | grep -q "isKeyguardShowing=true"; then
  echo "The phone is locked. Unlock it, keep the screen on, and run this again." >&2
  exit 2
fi

# Gradle turns ORG_GRADLE_PROJECT_<name> into the project property <name>.
export ORG_GRADLE_PROJECT_melodiaAppIdSuffix=".itest"

echo "Building the test app to check its application id..."
flutter build apk --debug -t integration_test/app_test.dart >/dev/null
ID="$("$AAPT" dump packagename build/app/outputs/flutter-apk/app-debug.apk)"
if [ "$ID" != "$TEST_ID" ]; then
  echo "Refusing to run: the test build's id is '$ID', not $TEST_ID." >&2
  exit 1
fi
echo "Test app id is $ID. Running with --no-uninstall."

STATUS=0
if [ -n "$DEVICE" ]; then
  flutter test integration_test/app_test.dart -d "$DEVICE" --no-uninstall || STATUS=$?
  "$ADB" -s "$DEVICE" uninstall "$TEST_ID" >/dev/null 2>&1 || true
else
  flutter test integration_test/app_test.dart --no-uninstall || STATUS=$?
  "$ADB" uninstall "$TEST_ID" >/dev/null 2>&1 || true
fi
exit "$STATUS"
