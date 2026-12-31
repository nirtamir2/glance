#!/bin/bash
set -euo pipefail
mkdir -p build
clang++ -std=c++17 -O3 -fvisibility=hidden -I.deps/sp/src -I.deps/ct2/include -I.deps/ct2/third_party/spdlog/include -c mac/Translate.cc -o build/Translate.o
libtool -static -no_warning_for_no_symbols -o build/libglancemt.a build/Translate.o \
  .deps/spbuild/src/libsentencepiece.a $(find .deps/ct2build -name '*.a' -type f | sort)
