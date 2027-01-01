#!/bin/bash
set -euo pipefail
out=$PWD/build/mobile/android
tools=$ANDROID_HOME/build-tools/36.0.0
api=$ANDROID_HOME/platforms/android-36/android.jar
mkdir -p "$out/classes" "$out/lib/arm64-v8a" "$out/assets"
cp -Rc build/mobile/{Models,Licenses} "$out/assets/"
mkdir -p "$out/res/drawable-nodpi"
cp build/mobile/glance.png "$out/res/drawable-nodpi/"
"$tools/aapt2" compile --dir "$out/res" -o "$out/icons.zip"
cp "$out"/ui/{libglance.so,lib/libvoice.so} "$out/lib/arm64-v8a"
"$JAVA_HOME/bin/javac" -source 17 -target 17 -classpath "$api" -d "$out/classes" \
    mobile/android/MainActivity.java "$out/ui/android/java/org/bloodlang/ui/"*.java
"$tools/aapt2" link -I "$api" "$out/icons.zip" --manifest mobile/android/AndroidManifest.xml -A "$out/assets" -0 bin -0 tzf -o "$out/base.apk"
cd "$out"
"$JAVA_HOME/bin/jar" cf classes.jar -C classes .
"$tools/d8" --lib "$api" --min-api 28 --output . classes.jar
zip -q -0 base.apk classes.dex lib/arm64-v8a/*.so
"$tools/zipalign" -P 16 -f 4 base.apk aligned.apk
key=$HOME/.android/debug.keystore
if [[ ! -f $key ]]; then
  key=$PWD/debug.keystore
  if [[ ! -f $key ]]; then
    "$JAVA_HOME/bin/keytool" -genkeypair -keystore "$key" -alias androiddebugkey -keyalg RSA \
        -storepass android -keypass android -validity 3650 -dname 'CN=Android Debug,O=Android,C=US'
  fi
fi
"$tools/apksigner" sign --ks "$key" --ks-pass pass:android --out Glance.apk aligned.apk
"$tools/apksigner" verify Glance.apk
rm -f aligned.apk base.apk
