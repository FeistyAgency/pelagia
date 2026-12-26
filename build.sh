#!/bin/zsh
# Builds Pelagia.app into ./dist (no Xcode project, no dependencies)
set -e
cd "$(dirname "$0")"
APP=dist/Pelagia.app
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -O -wmo -swift-version 5 -target arm64-apple-macosx14.0 Sources/*.swift -o "$APP/Contents/MacOS/Pelagia"
rsync -a --delete Shaders "$APP/Contents/Resources/"
rsync -a Resources/ "$APP/Contents/Resources/"
[ -f Info.plist ] && cp Info.plist "$APP/Contents/Info.plist"
codesign --force -s - "$APP" 2>/dev/null || true
echo built "$APP"
