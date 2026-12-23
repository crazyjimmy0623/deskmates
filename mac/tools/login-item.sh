#!/bin/bash
# 開機（登入）自動開 Deskmates：裝一個 LaunchAgent，跑 build/Deskmates.app
# 用法：tools/login-item.sh          裝好並馬上開
#       tools/login-item.sh remove   拿掉（之後要自己開）
# 當掉會自己重開；右鍵「結束 Deskmates」就真的關掉，下次登入才再開
# 設定裡的「開機時啟動」看得到這一個，在那裡關掉也會拿掉它；兩邊都開的話 App 打開時會只留這一個
set -e
cd "$(dirname "$0")/.."

LABEL=com.crazyjimmy0623.deskmates
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
BIN="$PWD/build/Deskmates.app/Contents/MacOS/Deskmates"
DOMAIN="gui/$(id -u)"

# 以前叫 KnightNotch 時裝的那一個：裝新的、拿掉時都一起清掉，不然兩隻會一起開
OLD_LABEL=com.knightnotch.app
OLD_PLIST="$HOME/Library/LaunchAgents/$OLD_LABEL.plist"
drop_old() {
    launchctl bootout "$DOMAIN/$OLD_LABEL" 2>/dev/null || true
    rm -f "$OLD_PLIST"
    pkill -x KnightNotch 2>/dev/null || true
    for _ in $(seq 1 50); do pgrep -x KnightNotch >/dev/null || break; sleep 0.1; done
    if pgrep -x KnightNotch >/dev/null; then echo "舊的 KnightNotch 關不掉，先手動結束它再跑一次" >&2; exit 1; fi
}

if [ "$1" = "remove" ]; then
    drop_old
    launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
    rm -f "$PLIST"
    echo "拿掉了：登入時不會自動開"
    exit 0
fi

# 先把新的 plist 寫好、檢查過，才動正在跑的那個
[ -x "$BIN" ] || { echo "先跑 ./build.sh"; exit 1; }
mkdir -p "$(dirname "$PLIST")"
xml=$(printf '%s' "$BIN" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g')
tmp="$PLIST.new"
cat > "$tmp" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>$LABEL</string>
    <key>ProgramArguments</key><array><string>$xml</string></array>
    <key>RunAtLoad</key><true/>
    <key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
    <key>LimitLoadToSessionType</key><string>Aqua</string>
    <key>ProcessType</key><string>Interactive</string>
</dict>
</plist>
PLIST
plutil -lint -s "$tmp"

drop_old
launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
# 手動開的那隻先關，等它真的結束（不然新開的看到它還在會自己結束）
pkill -x Deskmates 2>/dev/null || true
for _ in $(seq 1 50); do pgrep -x Deskmates >/dev/null || break; sleep 0.1; done
if pgrep -x Deskmates >/dev/null; then echo "開著的 Deskmates 關不掉，先手動結束它再跑一次" >&2; rm -f "$tmp"; exit 1; fi
mv "$tmp" "$PLIST"
launchctl bootstrap "$DOMAIN" "$PLIST"
echo "裝好了：登入時自動開（${PLIST}）"
