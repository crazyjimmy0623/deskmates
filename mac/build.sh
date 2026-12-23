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
mkdir -p "$APP/Contents/Resources/shared" "$APP/Contents/Resources/creator"
cp ../src/shared/{png,art,sprites,iso}.js "$APP/Contents/Resources/shared/"
cp -R ../src/art "$APP/Contents/Resources/art"   # 遊戲的圖（DeskArt 的 Art.swift 和角色工作室都從這裡讀）
mkdir -p "$APP/Contents/Resources/renderer/fonts"
cp ../src/renderer/fonts/{GenSenRounded-M.woff2,GenSenRounded-B.woff2,OFL.txt} "$APP/Contents/Resources/renderer/fonts/"
mkdir -p "$APP/Contents/Resources/renderer/wallpaper"
cp ../src/renderer/wallpaper/campfire.js "$APP/Contents/Resources/renderer/wallpaper/"   # 內建的像素營火（Campfire.swift 跑它畫背景）
cp ../src/creator/{index.html,editor.js,editor.css,model.js,Deskmates.aseprite} "$APP/Contents/Resources/creator/"
cp LICENSE "$APP/Contents/Resources/LICENSE-Mac.txt"
cp ../LICENSE "$APP/Contents/Resources/LICENSE-Deskmates.txt"
cp tools/claude-hooks/claude-status.sh "$APP/Contents/Resources/"   # 設定卡幫 Claude Code 裝 hook 時指到這支
mkdir -p "$APP/Contents/Resources/wallpaper-tools"
cp tools/wallpaper/*.py "$APP/Contents/Resources/wallpaper-tools/"   # 桌布分頁的 Wallpaper Engine 鍵：拆場景、轉影片

# 音樂封面：系統只把封面給蘋果簽名的程式，借系統的 perl 載入 mediaremote-adapter（開源、BSD-3）去讀
MRA=tools/mediaremote-adapter
MRA_BIN=.build/mediaremote-adapter/MediaRemoteAdapter
MRA_FLAGS=(-dynamiclib -fobjc-arc -fvisibility=default -arch arm64 -arch x86_64 -mmacosx-version-min=14.0
    -I"$MRA/include" -I"$MRA/src" -framework Foundation -framework AppKit -framework UniformTypeIdentifiers
    -install_name @rpath/MediaRemoteAdapter.framework/MediaRemoteAdapter)
MRA_SRC=("$MRA"/src/adapter/*.m "$MRA"/src/private/*.m "$MRA"/src/utility/*.m)
# 原始碼（連檔名）或編譯參數變了才重編
MRA_SIG=$( (printf '%s\n' "${MRA_FLAGS[@]}" "${MRA_SRC[@]}"; cat "${MRA_SRC[@]}" "$MRA"/src/*/*.h "$MRA"/include/*.h) | shasum | cut -d' ' -f1)
if [ ! -f "$MRA_BIN" ] || [ "$(cat "$MRA_BIN.sig" 2>/dev/null)" != "$MRA_SIG" ]; then
    mkdir -p "$(dirname "$MRA_BIN")"
    clang "${MRA_FLAGS[@]}" -o "$MRA_BIN" "${MRA_SRC[@]}"
    echo "$MRA_SIG" > "$MRA_BIN.sig"
fi
mkdir -p "$APP/Contents/Resources/mediaremote-adapter/MediaRemoteAdapter.framework"
cp "$MRA_BIN" "$APP/Contents/Resources/mediaremote-adapter/MediaRemoteAdapter.framework/"
cp "$MRA/bin/mediaremote-adapter.pl" "$MRA/LICENSE" "$APP/Contents/Resources/mediaremote-adapter/"

cp tools/icon/AppIcon.icns "$APP/Contents/Resources/"   # 筆電小人（tools/icon/make-icon.swift 產）

# 版本號跟 Windows 共用一個：寫在 repo 最上層的 package.json
VERSION=$(sed -n 's/^  "version": *"\([^"]*\)".*/\1/p' ../package.json | head -1)
[ -n "$VERSION" ] || { echo "讀不到 package.json 的版本號"; exit 1; }

cat > "$APP/Contents/Info.plist" <<PLIST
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
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>NSAppleEventsUsageDescription</key><string>Deskmates 用它控制音樂播放、跳到正在播的分頁和 AI 所在的終端機視窗。 / Used to control music playback and to jump to the playing tab or an agent's terminal window.</string>
</dict>
</plist>
PLIST

# 發布用的固定憑證「Deskmates Release」放在自己的鑰匙圈（不進登入鑰匙圈，簽名時才不會一直問登入密碼）：
# ~/Library/Keychains/deskmates-release.keychain-db，密碼在登入鑰匙圈的「Deskmates Release p12」。
# 這台有就用它：自己編的、下載的都同一個簽名，來回換不用重給權限
REL_KC="$HOME/Library/Keychains/deskmates-release.keychain-db"
if [ -z "${DESKMATES_SIGN:-}" ] && [ -f "$REL_KC" ]; then
    if PASS=$(security find-generic-password -a deskmates -s "Deskmates Release p12" -w 2>/dev/null) && security unlock-keychain -p "$PASS" "$REL_KC" 2>/dev/null; then
        DESKMATES_SIGN="Deskmates Release"
        DESKMATES_KEYCHAIN="$REL_KC"
    fi
    unset PASS
fi

# 給別人下載的：不用這台電腦自己的簽名（別台不認得），到這裡就好，不動正在跑的那一隻。
# 有 DESKMATES_SIGN（發布流程從 GitHub secret 匯入的固定憑證「Deskmates Release」）就用它簽：
# macOS 記的是「這個 App＋這張憑證」，更新後系統給過的權限照樣有效。沒有就臨時簽（每次更新都要重給權限）
if [ -n "${DESKMATES_BIN:-}" ]; then
    REL="${DESKMATES_SIGN:--}"
    codesign --force ${DESKMATES_KEYCHAIN:+--keychain "$DESKMATES_KEYCHAIN"} -s "$REL" "$APP/Contents/Resources/mediaremote-adapter/MediaRemoteAdapter.framework/MediaRemoteAdapter"
    codesign --force ${DESKMATES_KEYCHAIN:+--keychain "$DESKMATES_KEYCHAIN"} -s "$REL" "$APP"
    codesign -dr - "$APP" 2>&1 | tail -1
    echo "完成：$APP"
    exit 0
fi

# 有 tools/setup-signing.sh 做的固定簽名就用它：重編後系統給過的「輔助使用」權限不會失效
# 名字是「Deskmates Local」；以前做的叫「KnightNotch Local」「BunbunNotch Local」，有的話照用（換一張系統給過的權限要重給）
HASH=""
if [ -n "${DESKMATES_SIGN:-}" ]; then
    codesign --force ${DESKMATES_KEYCHAIN:+--keychain "$DESKMATES_KEYCHAIN"} -s "$DESKMATES_SIGN" "$APP/Contents/Resources/mediaremote-adapter/MediaRemoteAdapter.framework/MediaRemoteAdapter"
    codesign --force ${DESKMATES_KEYCHAIN:+--keychain "$DESKMATES_KEYCHAIN"} -s "$DESKMATES_SIGN" "$APP"
    echo "完成：${APP}（簽名：${DESKMATES_SIGN}）"
else
    for ID in "Deskmates Local" "KnightNotch Local" "BunbunNotch Local"; do
        HASH=$(security find-identity -v -p codesigning 2>/dev/null | awk -v id="\"$ID\"" 'index($0, id) { print $2; exit }')
        [ -n "$HASH" ] && break
    done
    SIGN="${HASH:--}"
    codesign --force -s "$SIGN" "$APP/Contents/Resources/mediaremote-adapter/MediaRemoteAdapter.framework/MediaRemoteAdapter"
    if [ -n "$HASH" ]; then
        codesign --force -s "$HASH" "$APP"
    else
        codesign --force -s - "$APP"
        echo "（沒有固定簽名：每次重編都要重給輔助使用權限。跑一次 tools/setup-signing.sh 就好）"
    fi
    echo "完成：$APP"
fi

# 還裝著以前叫 KnightNotch 時的開機自動開：它跑的是舊的 app，新的會讓它。提醒換掉
if launchctl print "gui/$(id -u)/com.knightnotch.app" >/dev/null 2>&1; then
    echo "還裝著舊名字（KnightNotch）的開機自動開：跑一次 tools/login-item.sh 換成 Deskmates"
fi

# 裝了開機自動開（tools/login-item.sh）就順便重開，換成新編的
# （設定裡關掉「開機時啟動」會刪掉那個檔，launchd 要到登出才忘記它：這時候叫它重開，App 會自己結束）
if [ -f "$HOME/Library/LaunchAgents/com.crazyjimmy0623.deskmates.plist" ] && launchctl print "gui/$(id -u)/com.crazyjimmy0623.deskmates" >/dev/null 2>&1; then
    launchctl kickstart -k "gui/$(id -u)/com.crazyjimmy0623.deskmates"
    echo "已重開 Deskmates"
fi
