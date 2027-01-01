#!/bin/bash
set -euo pipefail
cd .deps
# Only the CPU kernels and integer matrix backend are needed on Apple Silicon.
if [[ ! -f ct2/third_party/ruy/third_party/cpuinfo/CMakeLists.txt ]]; then
  git -C ct2 submodule update --init --depth 1 --jobs 2 third_party/spdlog third_party/ruy
  git -C ct2/third_party/ruy submodule update --init --depth 1 third_party/cpuinfo
fi
if [[ ${1:-} == --sources-only ]]; then exit 0; fi
options=("-DCMAKE_CXX_FLAGS=-ffile-prefix-map=$PWD=vendor" "-DCMAKE_C_FLAGS=-ffile-prefix-map=$PWD=vendor" -DCMAKE_BUILD_TYPE=Release -DCMAKE_POLICY_VERSION_MINIMUM=3.5 -DCMAKE_OSX_DEPLOYMENT_TARGET=15.0)
cmake -S ct2 -B ct2build "${options[@]}" -DWITH_MKL=OFF -DWITH_ACCELERATE=ON -DWITH_RUY=ON -DOPENMP_RUNTIME=NONE -DBUILD_CLI=OFF -DBUILD_SHARED_LIBS=OFF -DENABLE_CPU_DISPATCH=OFF -DRUY_MINIMAL_BUILD=ON
cmake --build ct2build -j 6 --target ctranslate2
cmake -S sp -B spbuild "${options[@]}" -DSPM_ENABLE_SHARED=OFF -DSPM_ENABLE_TCMALLOC=OFF
cmake --build spbuild -j 5 --target sentencepiece-static
