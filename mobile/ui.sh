#!/bin/bash
set -euo pipefail
target=$1
platform=ios
if [[ $target == android ]]; then platform=android; fi
out=build/mobile/$target/ui
mkdir -p "$out/src" "$out/lib"
cp mobile/$platform/{package.blood,package.lock} "$out"
cp src/captions.blood mobile/src/screen.blood mobile/$platform/surface.blood "$out/src"
sed "s/blood_ios_/blood_${platform}_/g; s/ui\.ios\.Surface/ui.$platform.Surface/g" mobile/src/host.blood > "$out/src/host.blood"
cd "$out"
blood pkg fetch
# Blood caches each dependency by the content digest in its lockfile.
cache="${BLOOD_CACHE_DIR:-$HOME/.cache/blood}/v1/pkgs"
package_path() {
  awk -v name="\"$1\"" '$1=="name:" {found=($2==name)} found && $1=="hash:" {print $2; exit}' package.lock | tr -d '"' | cut -d: -f2
}
ui="$cache/$(package_path ui)"
if [[ $target == android ]]; then
  android="$cache/$(package_path ui.android)"
  mkdir -p android mac
  if [[ ! -f android/AndroidApp.h ]]; then
    cp -R "$android"/{host,java,AndroidApp.h} android/
    cp "$ui"/{ui_host_abi.h,ui_host_abi_gen.h,ui_clips.h,ui_icons.h} .
    cp "$ui"/mac/ui_types.h mac/
  fi
  blood build --emit cdylib --target android-arm64 -o libglance.so
else
  arch=ios-arm64
  if [[ $target == sim ]]; then arch=ios-sim-arm64; fi
  echo "$ui" > ui.path
  blood build --emit staticlib --emit-header BloodApp.h --target "$arch" -o libglance.a
fi
