#!/bin/bash
# Builds "Koi Wallpaper.app" next to this script's parent folder: the native Metal pond (native/).
set -euo pipefail
cd "$(dirname "$0")"
A="../Koi Wallpaper.app/Contents"
(cd ../native && swift build -c release --product KoiWallpaper) || exit 1
rm -rf "../Koi Wallpaper.app" && mkdir -p "$A/MacOS" "$A/Resources/Fonts" icon.iconset
cp ../native/.build/release/KoiWallpaper "$A/MacOS/KoiWallpaper"
cp ../native/Sources/KoiRender/Fonts/*.ttf ../native/Sources/KoiRender/Fonts/OFL-*.txt "$A/Resources/Fonts/"
cp ../src/LICENSE "$A/Resources/LICENSE-ascii-koi.txt"
for s in 16 32 128 256 512; do
  rsvg-convert -w $s -h $s icon.svg -o icon.iconset/icon_${s}x${s}.png
  rsvg-convert -w $((s*2)) -h $((s*2)) icon.svg -o icon.iconset/icon_${s}x${s}@2x.png
done
iconutil -c icns icon.iconset -o "$A/Resources/AppIcon.icns" && rm -rf icon.iconset
cat > "$A/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Koi Wallpaper</string>
<key>CFBundleIdentifier</key><string>local.koi-wallpaper</string>
<key>CFBundleExecutable</key><string>KoiWallpaper</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>2.0</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
P
codesign --force -s - "../Koi Wallpaper.app"
echo built
