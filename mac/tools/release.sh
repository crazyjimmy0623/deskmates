#!/bin/bash
# 包給別人下載的：build/release/Deskmates-<版本>-mac.dmg（官網的下載鍵抓這個）和 -mac.zip（附 INSTALL.txt）
# M 系列和 Intel 的 Mac 都能跑（一顆通用的執行檔）。沒有 Apple 的簽名，下載的人第一次打開要到
# 「系統設定 → 隱私權與安全性」按「強制打開」。不動這台正在跑的那一隻。
# 版本號跟 Windows 共用：repo 最上層 package.json 的 "version"
set -e
cd "$(dirname "$0")/.."

SCRATCH=.build/universal
swift build -c release --arch arm64 --arch x86_64 --scratch-path "$SCRATCH"
BIN="$(swift build -c release --arch arm64 --arch x86_64 --scratch-path "$SCRATCH" --show-bin-path)/Deskmates"

OUT=build/release
rm -rf "$OUT"
mkdir -p "$OUT"
DESKMATES_BIN="$BIN" DESKMATES_APP="$OUT/Deskmates.app" ./build.sh

VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$OUT/Deskmates.app/Contents/Info.plist")
ZIP="$OUT/Deskmates-$VERSION-mac.zip"
ditto -c -k --keepParent "$OUT/Deskmates.app" "$ZIP"
zip -q -j "$ZIP" tools/INSTALL.txt
tools/dmg/make-dmg.sh "$OUT/Deskmates.app" "$OUT/Deskmates-$VERSION-mac.dmg"

echo "架構：$(lipo -archs "$OUT/Deskmates.app/Contents/MacOS/Deskmates")"
codesign --verify --strict "$OUT/Deskmates.app"
echo "簽名：好的（沒有 Apple 的簽名，只有自己簽：$(codesign -dr - "$OUT/Deskmates.app" 2>&1 | tail -1)）"
echo "完成：${ZIP}（$(du -h "$ZIP" | cut -f1 | tr -d ' ')）"
