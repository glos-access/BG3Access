#!/bin/bash
# Builds dist/BG3 Access.app, the installer and starter for players, and a zip of it.
#   tools/macos/build-app.sh [version]        without one: the version git describes
# Needs the extender: tools/macos/build-native.sh makes it in build/macos/se-build; BG3ACCESS_BUILD names another folder.
set -eu
root=$(cd "$(dirname "$0")/../.." && pwd)
build=${BG3ACCESS_BUILD:-$root/build/macos/se-build}
version=${1:-$(git -C "$root" describe --tags --always --exclude dev | sed 's/^v//')}
app="$root/dist/BG3 Access.app"
payload="$app/Contents/Resources/payload"
for file in libbg3access.dylib libprism.dylib; do [ -f "$build/$file" ] || { echo "Missing: $build/$file" >&2; exit 1; }; done
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$payload"
clang++ -std=c++20 -O2 -fobjc-arc -arch arm64 -mmacosx-version-min=14.0 -Wall -Wno-deprecated-declarations "$root/tools/macos/installer/main.mm" \
    -framework AppKit -lcompression -o "$app/Contents/MacOS/BG3 Access"
python3 "$root/tools/macos/build-pak.py" "$payload/BG3Access.pak"
cp "$root/BG3Access/Mods/BG3Access/meta.lsx" "$root/tools/macos/installer/start.sh" "$payload/"
# Without its local names the library is half as large; the build folder keeps the one crash reports are read with.
for file in libbg3access.dylib libprism.dylib; do cp "$build/$file" "$payload/"; strip -x "$payload/$file"; codesign --force --sign - "$payload/$file"; done
# The game version BG3 Access was checked with on the Mac.
cp "$root/tools/macos/proven.txt" "$payload/"
cp "$root/THIRD-PARTY-NOTICES.md" "$root/LICENSE" "$app/Contents/Resources/"
cp -R "$root/tools/macos/installer/"*.lproj "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
    <key>CFBundleIdentifier</key><string>io.github.glos-access.bg3access</string>
    <key>CFBundleName</key><string>BG3 Access</string>
    <key>CFBundleExecutable</key><string>BG3 Access</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$version</string>
    <key>CFBundleVersion</key><string>$version</string>
    <key>CFBundleLocalizations</key><array><string>en</string><string>de</string><string>ru</string></array>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSDocumentsFolderUsageDescription</key><string>The game keeps its mods and key bindings in Documents.</string>
    <key>NSDesktopFolderUsageDescription</key><string>The report for a bug is saved on the Desktop.</string>
</dict></plist>
PLIST
# Signed for this Mac only ("ad hoc"); a downloaded copy has to be allowed once in System Settings.
codesign --force --sign - "$app"
codesign --verify --deep "$app"
zip="$root/dist/BG3Access-mac-$version.zip"
rm -f "$zip"
ditto -c -k --keepParent "$app" "$zip"
echo "$app"; du -sh "$app" | cut -f1; echo "$zip"; du -h "$zip" | cut -f1
