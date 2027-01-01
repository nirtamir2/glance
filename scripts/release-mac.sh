#!/bin/bash
# Build, sign, package, notarize and staple Glance for distribution outside the App Store.
#
#   SIGN_IDENTITY="Developer ID Application: Name (TEAMID)" NOTARY_PROFILE=glance-notary bash scripts/release-mac.sh
#
# Optional: SIGN_KEYCHAIN and NOTARY_KEYCHAIN name the keychains to use.
# NOTARY_KEYCHAIN defaults to the login keychain. Results go to build/release.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${SIGN_IDENTITY:?Set SIGN_IDENTITY to a Developer ID Application identity}"
: "${NOTARY_PROFILE:?Set NOTARY_PROFILE to a notarytool keychain profile}"
notary_keychain=${NOTARY_KEYCHAIN:-$HOME/Library/Keychains/login.keychain-db}
export PATH="$HOME/.blood/bin:$HOME/.cargo/bin:$PATH"
out=build/release
app=$out/Glance.app
dmg=$out/Glance.dmg

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

sign() {
  codesign --force --timestamp ${SIGN_KEYCHAIN:+--keychain "$SIGN_KEYCHAIN"} --sign "$SIGN_IDENTITY" "$@"
}

notarize() {
  local result=$work/notary.json id status
  xcrun notarytool submit "$1" --keychain-profile "$NOTARY_PROFILE" --keychain "$notary_keychain" \
    --wait --timeout 30m --output-format json > "$result" || true
  id=$(plutil -extract id raw "$result" 2>/dev/null || true)
  status=$(plutil -extract status raw "$result" 2>/dev/null || true)
  echo "Notarization of $(basename "$1"): ${status:-failed} ${id}"
  if [[ "$status" != Accepted ]]; then
    cat "$result" >&2
    if [[ -n "$id" ]]; then
      xcrun notarytool log "$id" --keychain-profile "$NOTARY_PROFILE" --keychain "$notary_keychain" >&2 || true
    fi
    return 1
  fi
}

make test
account=$(plutil -extract CFBundleIdentifier raw mac/Info.plist)
version=$(plutil -extract CFBundleShortVersionString raw mac/Info.plist)
test "$(.deps/sparkle/bin/generate_keys --account "$account" -p)" = "$(plutil -extract SUPublicEDKey raw mac/Updates.plist)" || {
  echo "Missing or mismatched Sparkle signing key for $account" >&2
  exit 1
}
rm -rf "$out"
mkdir -p "$out"
ditto --noextattr --noqtn build/Glance.app "$app"

# Load Sparkle only in distribution builds. This app is not sandboxed, so
# Sparkle's optional XPC services are not needed. Sign from the inside out.
/usr/libexec/PlistBuddy -c "Merge mac/Updates.plist" "$app/Contents/Info.plist"
framework=$app/Contents/Frameworks/Sparkle.framework
mkdir -p "$app/Contents/Frameworks"
ditto --noextattr --noqtn .deps/sparkle/Sparkle.framework "$framework"
cp .deps/sparkle/LICENSE "$app/Contents/Resources/Licenses/Sparkle.txt"
for name in Headers PrivateHeaders Modules XPCServices; do
  rm -rf "$framework/$name" "$framework/Versions/Current/$name"
done
sign --options runtime "$framework/Versions/Current/Autoupdate"
sign --options runtime "$framework/Versions/Current/Updater.app"
sign --options runtime "$framework"
sign --options runtime --entitlements mac/Glance.entitlements "$app"
codesign --verify --deep --strict --verbose=2 "$app"

# Staple the app before packaging so both downloads open offline.
ditto -c -k --keepParent "$app" "$work/Glance.zip"
notarize "$work/Glance.zip"
xcrun stapler staple "$app"
xcrun stapler validate "$app"
spctl -a -vv "$app"
syspolicy_check distribution "$app"
ditto -c -k --keepParent --noextattr --noqtn "$app" "$out/Glance.zip"

# Ship the feed in the same GitHub release as its archive. Only the feed
# uses /latest. Each signed enclosure refers to an immutable versioned URL.
mkdir "$work/feed"
cp "$out/Glance.zip" "$work/feed/"
.deps/sparkle/bin/generate_appcast --account "$account" \
  --download-url-prefix "https://github.com/nirtamir2/glance/releases/download/v$version/" "$work/feed"
cp "$work/feed/appcast.xml" "$out/"
bash scripts/check-update.sh

bash scripts/dmg.sh
sign "$dmg"
notarize "$dmg"
xcrun stapler staple "$dmg"
xcrun stapler validate "$dmg"
spctl -a -t open --context context:primary-signature -vv "$dmg"

cd "$out"
for name in Glance.dmg Glance.zip; do shasum -a 256 "$name" | tee "$name.sha256"; done
