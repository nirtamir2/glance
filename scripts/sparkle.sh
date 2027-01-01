#!/bin/bash
# Download Sparkle's official binary distribution, including its signing tools.
set -euo pipefail
cd "$(dirname "$0")/.."
version=2.11.2
hash=5bf1bedbee125ed4de7fa2499969976ba5bd8e2a5bd0c2e3a6ad8757178ac528
mkdir -p .deps
work=$(mktemp -d .deps/sparkle.XXXXXXXX)
trap 'rm -rf "$work"' EXIT
curl -fsSL --retry 3 "https://github.com/sparkle-project/Sparkle/releases/download/$version/Sparkle-$version.tar.xz" -o "$work/archive"
echo "$hash  $work/archive" | shasum -a 256 -c -
mkdir "$work/dist"
tar -xJf "$work/archive" -C "$work/dist"
codesign --verify --deep --strict "$work/dist/Sparkle.framework"
rm -rf .deps/sparkle
mv "$work/dist" .deps/sparkle
# Blood resolves package-local include directories but has no -F flag.
mkdir .deps/sparkle/include
ln -s ../Sparkle.framework/Headers .deps/sparkle/include/Sparkle
