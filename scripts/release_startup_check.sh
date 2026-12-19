#!/usr/bin/env bash
# Build the release APK (R8 shrinking on, as deck ships it) and check that it
# starts on the emulator: main() must reach runApp without an unhandled exception.
#
# Why (task #1368): shared_preferences_android 2.5.0 calls Kotlin through JNI by
# name but shipped no R8 keep rules, so every shipped build from 1.8.0 to 1.8.4
# died in SharedPreferences.getInstance() and stayed on the launch logo. Debug
# builds are not shrunk, so the debug-only checks never saw it.
#
# Run inside with-emulator (ci-flutter-emulator image). Signs with a throwaway
# key: the build runs with NOLUMIA_SIGNING=none so no release key is needed.
set -euo pipefail

PACKAGE=com.nolumia.qrcorebasic
ACTIVITY="$PACKAGE/.MainActivity"
# Logged by setupServiceLocator() right before runApp.
READY_LINE='[DI] Service locator setup complete'
TIMEOUT_SECONDS=${STARTUP_TIMEOUT_SECONDS:-120}
WORK=$(mktemp -d)
# java and keytool are not on PATH in the ci-flutter images (Gradle finds them
# through JAVA_HOME); apksigner and keytool need them there.
if [ -n "${JAVA_HOME:-}" ]; then
  export PATH="$JAVA_HOME/bin:$PATH"
fi

flutter pub get --enforce-lockfile

# x86_64 only: the emulator's own ABI, and a third of the build time.
NOLUMIA_SIGNING=none flutter build apk --release --target-platform android-x64

unsigned=$(find build/app/outputs/apk/release -name '*release*.apk' | head -n 1)
if [ -z "$unsigned" ]; then
  echo "::error::No release APK under build/app/outputs"
  exit 1
fi
echo "Release APK: $unsigned"

apksigner=$(find "${ANDROID_HOME:-/opt/android-sdk}/build-tools" -name apksigner | sort | tail -n 1)
keytool -genkeypair -keystore "$WORK/throwaway.jks" -storepass throwaway -keypass throwaway \
  -alias throwaway -keyalg RSA -keysize 2048 -validity 1 -dname "CN=release startup check" >/dev/null 2>&1
"$apksigner" sign --ks "$WORK/throwaway.jks" --ks-pass pass:throwaway --key-pass pass:throwaway \
  --out "$WORK/app.apk" "$unsigned"

adb install -r "$WORK/app.apk"
adb logcat -c
adb shell am start -n "$ACTIVITY" >/dev/null

deadline=$((SECONDS + TIMEOUT_SECONDS))
result=timeout
while [ $SECONDS -lt $deadline ]; do
  adb logcat -d > "$WORK/logcat.txt" </dev/null || true
  if grep -q 'Unhandled Exception\|FATAL EXCEPTION' "$WORK/logcat.txt"; then
    result=crashed
    break
  fi
  if grep -qF "$READY_LINE" "$WORK/logcat.txt"; then
    result=ready
    break
  fi
  sleep 2
done

# Leave the app a few seconds past runApp so an error on the first frame shows too.
if [ "$result" = ready ]; then
  sleep 5
  adb logcat -d > "$WORK/logcat.txt" </dev/null || true
  if grep -q 'Unhandled Exception\|FATAL EXCEPTION' "$WORK/logcat.txt"; then
    result=crashed
  fi
fi

grep -E ' (flutter|AndroidRuntime) ' "$WORK/logcat.txt" | tail -n 80 || true

case "$result" in
  ready)
    echo "Release build started: \"$READY_LINE\" logged, no unhandled exception"
    ;;
  crashed)
    echo "::error::The release build threw during startup (see the log above)"
    exit 1
    ;;
  *)
    echo "::error::The release build did not log \"$READY_LINE\" within ${TIMEOUT_SECONDS}s"
    exit 1
    ;;
esac
