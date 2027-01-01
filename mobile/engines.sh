#!/bin/bash
# Run from the repository root after fetching the pinned sources.
set -euo pipefail
target=$1
out=$PWD/build/mobile/$target
mkdir -p "$out"
case "$target" in
 android)
    triple=aarch64-linux-android
    opts=(-DCMAKE_TOOLCHAIN_FILE="$ANDROID_NDK_HOME/build/cmake/android.toolchain.cmake"
      -DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM=android-28 -DANDROID_SUPPORT_FLEXIBLE_PAGE_SIZES=ON
      -DWITH_ACCELERATE=OFF -DCMAKE_PROJECT_INCLUDE="$PWD/mobile/android/ct2.cmake")
    ;;
 ios|sim)
    sdk=iphoneos
    triple=aarch64-apple-ios
    if [[ $target == sim ]]; then sdk=iphonesimulator; triple+=-sim; fi
    opts=(-DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT="$sdk" -DCMAKE_OSX_ARCHITECTURES=arm64
      -DCMAKE_OSX_DEPLOYMENT_TARGET=17.4 -DWITH_ACCELERATE=ON)
    ;;
 *) exit 2 ;;
esac
cargo build --offline --release --manifest-path .deps/tinyasr/Cargo.toml --features c-api \
    --target-dir "$out/cargo" --target "$triple"
cp "$out/cargo/$triple/release/libtinyasr.a" "$out/"
opts+=(-DCPUINFO_BUILD_TOOLS=OFF -DCMAKE_MACOSX_BUNDLE=OFF -DCMAKE_BUILD_TYPE=Release -DCMAKE_POLICY_VERSION_MINIMUM=3.5 -DCMAKE_POSITION_INDEPENDENT_CODE=ON)
cmake -S .deps/ct2 -B "$out/ct" "${opts[@]}" -DWITH_MKL=OFF -DWITH_RUY=ON -DOPENMP_RUNTIME=NONE \
    -DBUILD_CLI=OFF -DBUILD_SHARED_LIBS=OFF -DENABLE_CPU_DISPATCH=OFF -DRUY_MINIMAL_BUILD=ON
cmake --build "$out/ct" -j 2 --target ctranslate2
if [[ $target != android ]]; then opts+=(-DCMAKE_PROJECT_INCLUDE="$PWD/mobile/ios/sentencepiece.cmake"); fi
cmake -S .deps/sp -B "$out/sp" "${opts[@]}" -DSPM_ENABLE_SHARED=OFF -DSPM_ENABLE_TCMALLOC=OFF
cmake --build "$out/sp" -j 2 --target sentencepiece-static
