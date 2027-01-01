#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
out=build/mobile/sim
xcrun --sdk iphonesimulator clang++ -std=c++17 -target arm64-apple-ios17.4-simulator \
  mobile/tests/stream.cc "$out/voice.cc.o" "$out/Translate.cc.o" "$out/libtinyasr.a" \
  "$out/sp/src/libsentencepiece.a" $(find "$out/ct" -name '*.a' | sort) -lz \
  -framework Foundation -framework Accelerate -o "$out/test-stream"
xcrun simctl spawn "${1:-booted}" "$PWD/$out/test-stream" "$PWD/build/mobile/Models"
