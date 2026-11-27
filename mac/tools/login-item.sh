#!/bin/bash
# 開機（登入）自動開 KnightNotch：裝一個 LaunchAgent，跑 build/KnightNotch.app
# 用法：tools/login-item.sh          裝好並馬上開
#       tools/login-item.sh remove   拿掉（之後要自己開）
# 當掉會自己重開；右鍵「結束 KnightNotch」就真的關掉，下次登入才再開
set -e
cd "$(dirname "$0")/.."

LABEL=com.knightnotch.app
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
BIN="$PWD/build/KnightNotch.app/Contents/MacOS/KnightNotch"
DOMAIN="gui/$(id -u)"

if [ "$1" = "remove" ]; then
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

launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
# 手動開的那隻先關，等它真的結束（不然新開的看到它還在會自己結束）
pkill -x KnightNotch 2>/dev/null || true
for _ in $(seq 1 50); do pgrep -x KnightNotch >/dev/null || break; sleep 0.1; done
mv "$tmp" "$PLIST"
launchctl bootstrap "$DOMAIN" "$PLIST"
echo "裝好了：登入時自動開（${PLIST}）"
