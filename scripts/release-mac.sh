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

make all
rm -rf "$out"
mkdir -p "$out"
ditto --noextattr --noqtn build/Glance.app "$app"

# Sign nested code first, then seal the app.
while IFS= read -r -d '' file; do
  if [[ "$file" != "$app/Contents/MacOS/Glance" ]] && file -b "$file" | grep -q Mach-O; then
    sign --options runtime "$file"
  fi
done < <(find "$app" -type f -print0)
sign --options runtime --entitlements mac/Glance.entitlements "$app"
codesign --verify --deep --strict --verbose=2 "$app"

# Staple the app before packaging so both downloads open offline.
ditto -c -k --keepParent "$app" "$work/Glance.zip"
notarize "$work/Glance.zip"
xcrun stapler staple "$app"
spctl -a -vv "$app"
ditto -c -k --keepParent --noextattr --noqtn "$app" "$out/Glance.zip"

mkdir "$work/dmg"
ditto "$app" "$work/dmg/Glance.app"
ln -s /Applications "$work/dmg/Applications"
hdiutil create -quiet -volname Glance -srcfolder "$work/dmg" -fs HFS+ -format UDZO "$dmg"
sign "$dmg"
notarize "$dmg"
xcrun stapler staple "$dmg"
xcrun stapler validate "$dmg"
spctl -a -t open --context context:primary-signature -vv "$dmg"

cd "$out"
for name in Glance.dmg Glance.zip; do shasum -a 256 "$name" | tee "$name.sha256"; done
