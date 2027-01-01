#!/bin/bash
set -euo pipefail
out=build/mobile/android
ndk=$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/darwin-x86_64/bin
mkdir -p "$out/ui/lib"
"$ndk/aarch64-linux-android28-clang++" -fPIC -O2 -std=c++17 -shared -static-libstdc++ \
    -Wl,--gc-sections,-z,defs,-z,max-page-size=16384,-soname,libvoice.so -Wl,--exclude-libs,ALL \
    -I.deps/tinyasr/include -I.deps/ct2/include -I.deps/sp/src -I.deps/ct2/third_party/spdlog/include \
    mobile/voice.cc mobile/android/voice-jni.cc mac/Translate.cc -Wl,--start-group \
    "$out/libtinyasr.a" "$out/sp/src/libsentencepiece.a" $(find "$out/ct" -name '*.a' | sort) \
    -Wl,--end-group -llog -landroid -ldl -lz -lm -o "$out/ui/lib/libvoice.so"
"$ndk/llvm-strip" --strip-unneeded "$out/ui/lib/libvoice.so"
