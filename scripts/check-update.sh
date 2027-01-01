#!/bin/bash
# Validate the actual signed feed and the bytes served to Sparkle.
set -euo pipefail
cd "$(dirname "$0")/.."
out=${1:-build/release}
account=$(plutil -extract CFBundleIdentifier raw mac/Info.plist)
feed="$out/appcast.xml"
verify=(.deps/sparkle/bin/sign_update --account "$account" --verify)
"${verify[@]}" "$feed"
python3 - "$out" <<'PY'
from pathlib import Path
import plistlib
import subprocess
import sys
from xml.etree import ElementTree

out = Path(sys.argv[1])
info = plistlib.loads(Path('mac/Info.plist').read_bytes())
channel = ElementTree.parse(out / 'appcast.xml').find('channel')
ns = '{http://www.andymatuschak.org/xml-namespaces/sparkle}'
account = info['CFBundleIdentifier']
version = info['CFBundleShortVersionString']
item = channel.find('item')
archive = out / 'Glance.zip'
enclosure = item.find('enclosure')
assert channel.findtext(ns + 'bundleIdentifier') == account
assert item.findtext(ns + 'version') == info['CFBundleVersion']
assert item.findtext(ns + 'shortVersionString') == version
assert item.findtext(ns + 'minimumSystemVersion') == info['LSMinimumSystemVersion']
assert enclosure.get('url') == f'https://github.com/nirtamir2/glance/releases/download/v{version}/Glance.zip'
assert int(enclosure.get('length')) == archive.stat().st_size
subprocess.run(['.deps/sparkle/bin/sign_update', '--account', account, '--verify', archive,
                enclosure.attrib[ns + 'edSignature']], check=True)
print(f'Signed feed and archive verified for Glance {version}')
PY
