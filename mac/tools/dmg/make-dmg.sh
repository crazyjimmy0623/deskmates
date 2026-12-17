#!/bin/bash
# 把一個 Deskmates.app 包成 DMG：打開就是一個視窗，左邊 app、右邊「應用程式」捷徑，下面正中間是
# 動畫教學（site/src/mac-install.html，網頁檔不是程式，被擋的時候也打得開）。
# 用法：tools/dmg/make-dmg.sh <Deskmates.app> <輸出的 .dmg>（release.sh 會叫它）
# 只用系統內建的 hdiutil 和 Finder，不用裝別的。視窗的排版是叫 Finder 擺的：第一次跑時系統可能問
# 「要不要讓終端機控制 Finder」，按允許。Finder 擺不了（沒有權限、或沒有畫面）時照樣出 DMG，只是沒有背景和排版。
# 背景圖改字：swift tools/dmg/make-background.swift。圖示位置跟背景的箭頭要對得上（見那支的註解）。
set -e
cd "$(dirname "$0")/../.."

APP="$1"
DMG="$2"
[ -d "$APP" ] && [ -n "$DMG" ] || { echo "用法：$0 <Deskmates.app> <輸出.dmg>" >&2; exit 1; }

VOL=Deskmates
APP_POS="170, 150"
APPS_POS="490, 150"
GUIDE_POS="330, 330"
GUIDE="Install Guide.html"

T=$(mktemp -d)
MNT=""
cleanup() {
    [ -n "$MNT" ] && hdiutil detach "$MNT" -quiet -force 2>/dev/null || true
    rm -rf "$T"
}
trap cleanup EXIT

# 先放進一個資料夾，做成可寫的 DMG，掛起來讓 Finder 排版，最後壓縮成唯讀的
mkdir "$T/stage" "$T/stage/.background"
ditto "$APP" "$T/stage/Deskmates.app"
ln -s /Applications "$T/stage/Applications"
cp tools/dmg/background.tiff "$T/stage/.background/background.tiff"
# 動畫教學：圖示直接寫進檔案裡，一個檔就能開
ICON_B64=$(base64 -i ../site/media/icon.png | tr -d '\n') perl -pe 's/__ICON__/data:image\/png;base64,$ENV{ICON_B64}/g' \
    ../site/src/mac-install.html > "$T/stage/$GUIDE"
SetFile -a E "$T/stage/$GUIDE" 2>/dev/null || true   # 藏起 .html
# 換成播放鍵的圖示（不然 Finder 會拿網頁的縮圖，看起來像一張白紙）
swift -e 'import AppKit; let a = CommandLine.arguments; _ = NSWorkspace.shared.setIcon(NSImage(contentsOfFile: a[1]), forFile: a[2])' \
    tools/dmg/guide-icon.png "$T/stage/$GUIDE" 2>/dev/null || echo "（教學檔案的圖示沒換成：會是網頁縮圖）"

hdiutil create -quiet -volname "$VOL" -srcfolder "$T/stage" -fs HFS+ -format UDRW -ov "$T/rw.dmg"
MNT=$(hdiutil attach -readwrite -noverify -noautoopen "$T/rw.dmg" | awk -F'\t' '/\/Volumes\// { print $NF; exit }')
[ -d "$MNT" ] || { echo "掛不起來：$T/rw.dmg" >&2; exit 1; }
DISK=$(basename "$MNT")   # 這台已經掛著一個 Deskmates 的話會叫「Deskmates 1」

# 視窗 660×440（加上標題列）。不排序、圖示 128，背景用 .background 裡那張
if ! osascript <<OSA
tell application "Finder"
    tell disk "$DISK"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set the bounds of container window to {200, 120, 860, 588}
        set opts to the icon view options of container window
        set arrangement of opts to not arranged
        set icon size of opts to 128
        set text size of opts to 13
        set background picture of opts to file ".background:background.tiff"
        set position of item "Deskmates.app" of container window to {$APP_POS}
        set position of item "Applications" of container window to {$APPS_POS}
        set position of item "$GUIDE" of container window to {$GUIDE_POS}
        update without registering applications
        delay 2
        close
    end tell
end tell
OSA
then
    echo "::warning::Finder 沒辦法排 DMG 的視窗（可能是沒給「控制 Finder」的權限）：這份 DMG 沒有背景和排版" >&2
fi

# DMG 的圖示放在 Finder 排完之後（先放的話 Finder 關視窗時會把它弄掉）
cp tools/icon/AppIcon.icns "$MNT/.VolumeIcon.icns"
SetFile -a C "$MNT" 2>/dev/null || echo "（沒有 SetFile：DMG 的圖示會是預設的）"
rm -rf "$MNT/.fseventsd" "$MNT/.Trashes" 2>/dev/null || true
sync
hdiutil detach "$MNT" -quiet || { sleep 2; hdiutil detach "$MNT" -quiet -force; }
MNT=""

rm -f "$DMG"
hdiutil convert -quiet "$T/rw.dmg" -format UDZO -imagekey zlib-level=9 -o "$DMG"
echo "DMG：${DMG}（$(du -h "$DMG" | cut -f1 | tr -d ' ')）"
