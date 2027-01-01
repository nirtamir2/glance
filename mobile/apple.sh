#!/bin/bash
set -euo pipefail
target=$1
out=build/mobile/$target
app=$out/Glance.app
ui=$(cat "$out/ui/ui.path")
mkdir -p "$app"
sdk=iphoneos
triple=arm64-apple-ios17.4
if [[ $target == sim ]]; then sdk=iphonesimulator; triple+=-simulator; fi
cc=(xcrun --sdk "$sdk" clang -target "$triple" -O2 -fobjc-arc -Wno-deprecated-declarations)
for file in "$ui"/mac/metal_mac.m "$ui"/ios/BloodViewController.m mobile/ios/Main.m; do
    obj="$out/$(basename "$file").o"
    if [[ $file -nt $obj || $out/ui/BloodApp.h -nt $obj ]]; then
        "${cc[@]}" -std=c23 -I"$ui/ios" -I"$out/ui" -c "$file" -o "$obj"
    fi
done
for file in mobile/voice.cc mac/Translate.cc; do
    obj="$out/$(basename "$file").o"
    if [[ $file -nt $obj || mobile/voice.h -nt $obj ]]; then
        "${cc[@]}" -std=c++17 -I.deps/tinyasr/include -I.deps/sp/src -I.deps/ct2/include \
            -I.deps/ct2/third_party/spdlog/include -c "$file" -o "$obj"
    fi
done
"${cc[@]}" "$out"/*.m.o "$out"/*.cc.o "$out/ui/libglance.a" "$out/libtinyasr.a" \
    "$out/sp/src/libsentencepiece.a" $(find "$out/ct" -name '*.a' | sort) -lc++ -lz -Wl,-dead_strip \
    -framework UIKit -framework AVFoundation -framework AudioToolbox -framework Metal \
    -framework CoreVideo -framework CoreGraphics -framework CoreText -framework QuartzCore \
    -framework UniformTypeIdentifiers -framework ImageIO -framework IOSurface -framework Accelerate \
    -framework Foundation -o "$app/Glance"
cp mobile/ios/Info.plist "$app/"
cp build/mobile/Icon@*.png "$app/"
cp -Rc build/mobile/{Models,Licenses} "$app/"
codesign -s - -f "$app"
