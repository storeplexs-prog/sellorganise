#!/usr/bin/env bash
# Adds the platform folders and packages, then sets Android/Windows details.
set -e
flutter create --platforms=android,windows --org com.sellorganise --project-name sellorganise .
rm -rf test
flutter pub add firebase_core cloud_firestore firebase_auth intl dev:flutter_lints

# Firebase needs Android 6.0+ (minSdk 23)
for f in android/app/build.gradle.kts android/app/build.gradle; do
  if [ -f "$f" ]; then
    sed -i.bak -E 's/minSdk(Version)? *=? *flutter\.minSdkVersion/minSdk = 23/' "$f"
    rm -f "$f.bak"
  fi
done

# Internet permission + app name on Android
m=android/app/src/main/AndroidManifest.xml
if ! grep -q 'android.permission.INTERNET' "$m"; then
  sed -i.bak 's#<application#<uses-permission android:name="android.permission.INTERNET"/>\n    <application#' "$m"
  rm -f "$m.bak"
fi
sed -i.bak 's/android:label="sellorganise"/android:label="SellOrganise"/' "$m"
rm -f "$m.bak"

# Window title on PC
w=windows/runner/main.cpp
if [ -f "$w" ]; then
  sed -i.bak 's/L"sellorganise"/L"SellOrganise"/' "$w"
  rm -f "$w.bak"
fi
echo "prepare done"
