#!/bin/zsh
# Builds "Cat Cursor.app", zips it for download, and installs it in ~/Applications (skip with --no-install).
set -euo pipefail
cd "$(dirname "$0")"
# --emu is an opt-in local build. Never install it over the regular app or
# include private resources in a regular Cat Cursor release.
NAME="Cat Cursor"
IDENTIFIER="local.catcursor"
EXE="CatCursor"
OUT=build
flags=()
if [[ "${1:-}" == "--emu" ]]; then
  NAME="Emu Cursor"
  IDENTIFIER="local.emucursor"
  EXE="EmuCursor"
  OUT="build-emu"
  flags=(-D EMU)
elif [[ -n "${1:-}" && "${1:-}" != --no-install ]]; then
  echo "Usage: ./build.sh [--emu | --no-install]" >&2
  exit 2
fi
APP="$OUT/$NAME.app"
rm -rf "$OUT"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$OUT/Cat.iconset"
# One app for Apple Silicon and Intel, macOS 14 and later.
pids=()
for arch in arm64 x86_64; do
  swiftc "${flags[@]}" -O -wmo -target $arch-apple-macos14.0 -o "$OUT/$EXE-$arch" Sources/*.swift & pids+=($!)
done
for p in $pids; do wait $p; done
lipo -create "$OUT/$EXE-arm64" "$OUT/$EXE-x86_64" -output "$APP/Contents/MacOS/$EXE"
pids=()
for s in 16 32 128 256 512; do
  "$APP/Contents/MacOS/$EXE" --icon $s "$OUT"/Cat.iconset/icon_${s}x${s}.png & pids+=($!)
  "$APP/Contents/MacOS/$EXE" --icon $((s*2)) "$OUT"/Cat.iconset/icon_${s}x${s}@2x.png & pids+=($!)
done
for p in $pids; do wait $p; done
iconutil -c icns -o "$APP/Contents/Resources/Cat.icns" "$OUT"/Cat.iconset

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>$NAME</string>
    <key>CFBundleDisplayName</key><string>$NAME</string>
    <key>CFBundleIdentifier</key><string>$IDENTIFIER</string>
    <key>CFBundleExecutable</key><string>$EXE</string>
    <key>CFBundleIconFile</key><string>Cat</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.4</string>
    <key>CFBundleVersion</key><string>6</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleLocalizations</key><array>$(for f in Languages/*.json; do echo -n "<string>$(basename $f .json)</string>"; done)</array>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
# Copy only the upstream effects and UI translations. A stray file in a
# developer's Sounds directory must never become a bundled character voice.
resources="$APP/Contents/Resources"
mkdir -p "$resources/Sounds" "$resources/Languages"
cp Sounds/{fall,purr,roll,tap,tap2,voice-bear,voice-bunny,voice-cat,voice-dog,voice-fox,voice-picture}.wav "$resources/Sounds/"
cp Languages/*.json "$resources/Languages/"
codesign --force --deep --sign - -r="designated => identifier \"$IDENTIFIER\"" "$APP"
if [[ "$EXE" == EmuCursor ]]; then
  echo "Built locally: $APP"
  exit 0
fi
ditto -c -k --keepParent "$APP" build/Cat-Cursor.zip
[[ "${1:-}" == "--no-install" ]] && { echo "Built: build/Cat-Cursor.zip"; exit 0; }
mkdir -p ~/Applications
pkill -x CatCursor 2>/dev/null || true
rm -rf ~/Applications/"Cat Cursor.app"
cp -R "$APP" ~/Applications/
echo "Installed: ~/Applications/Cat Cursor.app"
