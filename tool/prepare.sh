#!/usr/bin/env bash
# Adds the platform folders and packages, then sets Android/Windows/Web details.
set -e
flutter create --platforms=android,windows,web --org com.sellorganise --project-name sellorganise .
rm -f test/widget_test.dart
flutter pub add firebase_core cloud_firestore firebase_auth intl flutter_inappwebview http url_launcher open_filex path_provider file_selector archive cryptography xml barcode mobile_scanner dev:flutter_lints local_auth shared_preferences printing firebase_storage image_picker desktop_drop image google_mlkit_text_recognition
# For the tests in test/ (not part of the built app).
flutter pub add 'dev:flutter_test:{"sdk":"flutter"}' dev:fake_cloud_firestore
flutter pub get

# The built-in browser package still asks for an old Android shrink setting
# that new build tools refuse; switch it to the supported one.
for d in "${PUB_CACHE:-}" "$HOME/.pub-cache" "${LOCALAPPDATA:-}/Pub/Cache"; do
  if [ -n "$d" ] && [ -d "$d" ]; then
    find "$d" -path '*flutter_inappwebview_android*' -name 'build.gradle*' 2>/dev/null | while read -r g; do
      sed -i.bak "s/proguard-android\.txt/proguard-android-optimize.txt/g" "$g" && rm -f "$g.bak"
      echo "patched $g"
    done
  fi
done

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
if ! grep -q 'REQUEST_INSTALL_PACKAGES' "$m"; then
  sed -i.bak 's#<application#<uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES"/>\n    <application#' "$m"
  rm -f "$m.bak"
fi
sed -i.bak 's/android:label="sellorganise"/android:label="SellOrganise"/' "$m"
rm -f "$m.bak"

# Camera for the phone's barcode scanner
if ! grep -q 'android.permission.CAMERA' "$m"; then
  sed -i.bak 's#<application#<uses-permission android:name="android.permission.CAMERA"/>\n    <uses-feature android:name="android.hardware.camera" android:required="false"/>\n    <application#' "$m"
  rm -f "$m.bak"
fi

# Plugging in a USB printer offers to open the app, which also allows printing.
if ! grep -q 'USB_DEVICE_ATTACHED' "$m"; then
  mkdir -p android/app/src/main/res/xml
  printf '<resources>\n    <usb-device class="7"/>\n</resources>\n' > android/app/src/main/res/xml/printer_filter.xml
  sed -i.bak 's#</activity>#<intent-filter><action android:name="android.hardware.usb.action.USB_DEVICE_ATTACHED"/></intent-filter>\n            <meta-data android:name="android.hardware.usb.action.USB_DEVICE_ATTACHED" android:resource="@xml/printer_filter"/>\n        </activity>#' "$m"
  rm -f "$m.bak"
fi

# Fingerprint unlock: Android needs its permission, a "fragment" activity and
# an AppCompat theme (older phones crash without it).
if ! grep -q 'USE_BIOMETRIC' "$m"; then
  sed -i.bak 's#<application#<uses-permission android:name="android.permission.USE_BIOMETRIC"/>\n    <application#' "$m"
  rm -f "$m.bak"
fi
find android/app/src/main -name MainActivity.kt | while read -r k; do
  sed -i.bak 's/FlutterActivity/FlutterFragmentActivity/g' "$k" && rm -f "$k.bak"
done
# Our MainActivity (also prints on a USB printer), under the generated package.
find android/app/src/main -name MainActivity.kt | while read -r k; do
  { grep '^package ' "$k"; cat tool/android/MainActivity.kt; } > "$k.new" && mv "$k.new" "$k"
done
for st in android/app/src/main/res/values*/styles.xml; do
  sed -i.bak 's#@android:style/Theme.Light.NoTitleBar#Theme.AppCompat.Light.NoActionBar#g; s#@android:style/Theme.Black.NoTitleBar#Theme.AppCompat.NoActionBar#g' "$st"
  rm -f "$st.bak"
done
for f in android/app/build.gradle.kts android/app/build.gradle; do
  if [ -f "$f" ] && ! grep -q 'androidx.appcompat' "$f"; then
    printf '\ndependencies {\n    implementation("androidx.appcompat:appcompat:1.7.0")\n}\n' >> "$f"
  fi
done

# Window title on PC
w=windows/runner/main.cpp
if [ -f "$w" ]; then
  sed -i.bak 's/L"sellorganise"/L"SellOrganise"/' "$w"
  rm -f "$w.bak"
fi

# Web app name, colours and title (installable from Chrome)
if [ -f web/manifest.json ]; then
  sed -i.bak -E 's/"name": *"[^"]*"/"name": "SellOrganise"/; s/"short_name": *"[^"]*"/"short_name": "SellOrganise"/; s/"background_color": *"[^"]*"/"background_color": "#FAFAFB"/; s/"theme_color": *"[^"]*"/"theme_color": "#1A1B3A"/; s/"description": *"[^"]*"/"description": "Run all your seller accounts in one place"/' web/manifest.json
  rm -f web/manifest.json.bak
fi
if [ -f web/index.html ]; then
  sed -i.bak 's#<title>[^<]*</title>#<title>SellOrganise</title>#' web/index.html
  # Something to see while the app downloads, instead of a blank page.
  sed -i.bak 's|<body>|<body><div id="so-load" style="position:fixed;inset:0;display:flex;align-items:center;justify-content:center;background:#1A1B3A;color:#fff;font:600 20px sans-serif">SellOrganise is opening...</div><script>addEventListener("flutter-first-frame",function(){var e=document.getElementById("so-load");if(e)e.remove()})</script>|' web/index.html
  # On Android, offer the APK instead of Chrome's "Install" shortcut.
  if ! grep -q 'apkBar' web/index.html; then
    awk '/<\/body>/{while ((getline l < "tool/apk_bar.html") > 0) print l} {print}' web/index.html > web/index.tmp
    mv web/index.tmp web/index.html
  fi
  rm -f web/index.html.bak
fi
# Our logo as the app icon everywhere.
for d in mdpi hdpi xhdpi xxhdpi xxxhdpi; do
  [ -d "android/app/src/main/res/mipmap-$d" ] && cp "assets/brand/android-$d.png" "android/app/src/main/res/mipmap-$d/ic_launcher.png"
done
[ -d windows/runner/resources ] && cp assets/brand/windows.ico windows/runner/resources/app_icon.ico
if [ -d web/icons ]; then
  cp assets/brand/favicon.png web/favicon.png
  for s in 192 512; do
    cp "assets/brand/web-$s.png" "web/icons/Icon-$s.png"
    cp "assets/brand/web-maskable-$s.png" "web/icons/Icon-maskable-$s.png"
  done
fi
echo "prepare done"

# Reading bills in the browser: the free text reader is kept on our own site,
# at fixed versions, so nothing comes from another website.
if command -v npm >/dev/null 2>&1; then
  t="$(mktemp -d)"
  (cd "$t" && npm pack -q tesseract.js@7.0.0 tesseract.js-core@7.0.0 @tesseract.js-data/eng@1.0.0 >/dev/null)
  mkdir -p web/ocr "$t/js" "$t/core" "$t/eng"
  tar xzf "$t"/tesseract.js-7.0.0.tgz -C "$t/js"
  tar xzf "$t"/tesseract.js-core-7.0.0.tgz -C "$t/core"
  tar xzf "$t"/tesseract.js-data-eng-1.0.0.tgz -C "$t/eng"
  cp "$t"/js/package/dist/tesseract.min.js "$t"/js/package/dist/worker.min.js web/ocr/
  cp "$t"/core/package/*lstm.wasm.js "$t"/core/package/*lstm.wasm web/ocr/
  cp "$t"/eng/package/4.0.0_best_int/eng.traineddata.gz web/ocr/
  rm -rf "$t"
fi

# The bill reader on Android comes with one alphabet; tell the shrinker the
# others are meant to be absent.
printf -- '-dontwarn com.google.mlkit.vision.text.**\n' >> android/app/proguard-rules.pro
