#!/bin/bash
# Cross-compile the first Glance mobile screen from macOS.
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$HOME/.blood/bin:$HOME/.cargo/bin:$PATH"
export RUSTUP_TOOLCHAIN=${RUSTUP_TOOLCHAIN:-1.93.1}
unset MACOSX_DEPLOYMENT_TARGET
case ${1:-} in
  android)
    export ANDROID_HOME=${ANDROID_HOME:-$HOME/Library/Android/sdk}
    export ANDROID_NDK_HOME=${ANDROID_NDK_HOME:-$ANDROID_HOME/ndk/27.1.12297006}
    export JAVA_HOME=${JAVA_HOME:-/Applications/Android Studio.app/Contents/jbr/Contents/Home}
    ;;
  ios|sim) ;;
  *) echo 'Usage: bash mobile/build.sh sim|ios|android' >&2; exit 2 ;;
esac
target=$1
bash scripts/deps.sh --sources-only
python3 mobile/models.py
bash scripts/licenses.sh build/mobile/Licenses
swiftc mobile/icon.swift -o build/mobile/icon
build/mobile/icon
bash mobile/engines.sh "$target"
if [[ $target == android ]]; then bash mobile/android/native.sh; fi
bash mobile/ui.sh "$target"
if [[ $target == android ]]; then
    bash mobile/android/apk.sh
    echo "Built build/mobile/android/Glance.apk"
else
    bash mobile/apple.sh "$target"
    codesign --verify --strict "build/mobile/$target/Glance.app"
    echo "Built build/mobile/$target/Glance.app"
fi
