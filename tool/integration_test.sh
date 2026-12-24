#!/bin/sh
# Runs the on-device integration test safely.
#
# `flutter test integration_test` uninstalls the app it installed when it
# finishes. android/app/build.gradle.kts gives integration-test builds their
# own application id (com.example.melodia.itest), so only that test app is
# installed and removed. This script checks that before running anything.
#
#   tool/integration_test.sh [device-id]
set -eu
cd "$(dirname "$0")/.."

DEVICE="${1:-}"
AAPT="$(ls "${ANDROID_HOME:-$HOME/Library/Android/sdk}"/build-tools/*/aapt2 2>/dev/null | sort | tail -1)"

echo "Building the test app to check its application id..."
flutter build apk --debug -t integration_test/app_test.dart >/dev/null
ID="$("$AAPT" dump packagename build/app/outputs/flutter-apk/app-debug.apk)"
if [ "$ID" != "com.example.melodia.itest" ]; then
  echo "Refusing to run: the test build's id is '$ID', not com.example.melodia.itest." >&2
  echo "Running it would uninstall the real app afterwards." >&2
  exit 1
fi
echo "Test app id is $ID. Running."

if [ -n "$DEVICE" ]; then
  flutter test integration_test/app_test.dart -d "$DEVICE"
else
  flutter test integration_test/app_test.dart
fi
