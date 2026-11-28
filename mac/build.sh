#!/bin/bash
# 編譯並包成 build/Deskmates.app
# 給別人下載的那一包用 tools/release.sh（它會叫這支，帶 DESKMATES_BIN＝編好的執行檔、DESKMATES_APP＝包到哪）
set -e
cd "$(dirname "$0")"

BIN="${DESKMATES_BIN:-}"
if [ -z "$BIN" ]; then
    swift build -c release
    BIN=.build/release/Deskmates
fi

APP="${DESKMATES_APP:-build/Deskmates.app}"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/Deskmates"
mkdir -p "$APP/Contents/Resources"
cp tools/claude-hooks/claude-status.sh "$APP/Contents/Resources/"   # 設定卡幫 Claude Code 裝 hook 時指到這支
mkdir -p "$APP/Contents/Resources/wallpaper-tools"
cp tools/wallpaper/*.py "$APP/Contents/Resources/wallpaper-tools/"   # 桌布分頁的 Wallpaper Engine 鍵：拆場景、轉影片

mkdir -p "$APP/Contents/Resources"
cp tools/icon/AppIcon.icns "$APP/Contents/Resources/"   # 小騎士的頭（tools/icon/make-icon.swift 產）

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Deskmates</string>
    <key>CFBundleDisplayName</key><string>Deskmates</string>
    <key>CFBundleIdentifier</key><string>com.crazyjimmy0623.deskmates</string>
    <key>CFBundleExecutable</key><string>Deskmates</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1.0</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>NSAppleEventsUsageDescription</key><string>Deskmates 用它控制音樂播放、跳到正在播的分頁和 AI 所在的終端機視窗。 / Used to control music playback and to jump to the playing tab or an agent's terminal window.</string>
</dict>
</plist>
PLIST

# 給別人下載的：不用這台電腦自己的簽名（別台不認得），到這裡就好，不動正在跑的那一隻
if [ -n "${DESKMATES_BIN:-}" ]; then
    codesign --force -s - "$APP"
    echo "完成：$APP"
    exit 0
fi

# 有 tools/setup-signing.sh 做的固定簽名就用它：重編後系統給過的「輔助使用」權限不會失效
# 名字是「Deskmates Local」；以前做的叫「KnightNotch Local」「BunbunNotch Local」，有的話照用（換一張系統給過的權限要重給）
HASH=""
for ID in "Deskmates Local" "KnightNotch Local" "BunbunNotch Local"; do
    HASH=$(security find-identity -v -p codesigning 2>/dev/null | awk -v id="\"$ID\"" 'index($0, id) { print $2; exit }')
    [ -n "$HASH" ] && break
done
if [ -n "$HASH" ]; then
    codesign --force -s "$HASH" "$APP"
else
    codesign --force -s - "$APP"
    echo "（沒有固定簽名：每次重編都要重給輔助使用權限。跑一次 tools/setup-signing.sh 就好）"
fi
echo "完成：$APP"

# 還裝著以前叫 KnightNotch 時的開機自動開：它跑的是舊的 app，新的會讓它。提醒換掉
if launchctl print "gui/$(id -u)/com.knightnotch.app" >/dev/null 2>&1; then
    echo "還裝著舊名字（KnightNotch）的開機自動開：跑一次 tools/login-item.sh 換成 Deskmates"
fi

# 裝了開機自動開（tools/login-item.sh）就順便重開，換成新編的
if launchctl print "gui/$(id -u)/com.crazyjimmy0623.deskmates" >/dev/null 2>&1; then
    launchctl kickstart -k "gui/$(id -u)/com.crazyjimmy0623.deskmates"
    echo "已重開 Deskmates"
fi
