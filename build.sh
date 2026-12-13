#!/bin/sh
set -eu
cd "$(dirname "$0")"
python3 - <<'PY'
import json
with open('catalog.json') as f:
    rows = json.load(f)
assert rows and len({r['id'] for r in rows}) == len(rows), "Supply channels with unique IDs"
PY
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
app="$temp/TuneRoost.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources"
cp -X catalog.json "$app/Resources/"
printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>CFBundleExecutable</key><string>TuneRoost</string><key>CFBundleIdentifier</key><string>local.tuneroost.player</string><key>CFBundlePackageType</key><string>APPL</string></dict></plist>' > "$app/Info.plist"
swiftc -O main.swift -o "$app/MacOS/TuneRoost"
codesign --force --sign - "$temp/TuneRoost.app"
ditto --norsrc "$temp/TuneRoost.app" TuneRoost.app
