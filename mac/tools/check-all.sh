#!/bin/bash
# 一次跑完所有自動檢查：島的測試（swift test），加上 DeskArt／DeskCore 跟 Windows 的 JavaScript 逐筆對照。
# 要有 node。用法：tools/check-all.sh（在 mac/ 裡跑）
set -u
cd "$(dirname "$0")/.."
REPO=..
OUT=$(mktemp -d)
FAIL=0
step() { echo "== $1"; }
ok() { if [ "$1" -eq 0 ]; then echo "   通過"; else echo "   ✘ 沒過"; FAIL=1; fi; }

step "島的測試"
# 只裝 Command Line Tools（沒有 Xcode）時，swift test 有時不會自己帶上測試巨集的外掛路徑，編到一半說找不到 TestingMacros；直接指給它
PLUG=/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing
TESTARGS=(); [ -d "$PLUG" ] && TESTARGS=(-Xswiftc -plugin-path -Xswiftc "$PLUG")
swift test ${TESTARGS[@]+"${TESTARGS[@]}"} >"$OUT/test.log" 2>&1; R=$?; grep -E "✘|Test run" "$OUT/test.log" | tail -5; ok $R
if [ "$R" -ne 0 ]; then grep -E 'error:|Expectation failed' "$OUT/test.log" | sort -u | head -40; fi

step "Windows 的測試（兩邊的字、圖示、顏色表也在這裡對）"
(cd "$REPO" && node --test scripts/) >"$OUT/node.log" 2>&1; R=$?; grep -E "^ℹ (pass|fail)" "$OUT/node.log"; ok $R
if [ "$R" -ne 0 ]; then grep -E "^not ok|✖" "$OUT/node.log" | head -20; fi

swift build -c release --product deskart-check >"$OUT/build.log" 2>&1 || { echo "deskart-check 編不過"; tail -20 "$OUT/build.log"; exit 1; }
CHECK=$(swift build -c release --product deskart-check --show-bin-path)/deskart-check

for kind in sprites core iso room; do
    step "對照 $kind"
    case $kind in
        sprites) JS=record.js ;;
        *) JS=record-$kind.js ;;
    esac
    D="$OUT/$kind"; mkdir -p "$D"
    node tools/deskart/$JS "$REPO" "$D" >"$D/record.log" 2>&1 || { echo "   ✘ $JS 跑不起來"; tail -5 "$D/record.log"; FAIL=1; continue; }
    if [ $kind = sprites ]; then "$CHECK" "$D" >"$D/check.log" 2>&1; else "$CHECK" $kind "$D" >"$D/check.log" 2>&1; fi
    R=$?; if [ "$R" -eq 0 ]; then tail -3 "$D/check.log"; else tail -25 "$D/check.log"; fi; ok $R
done

echo
[ $FAIL -eq 0 ] && echo "全部通過" || echo "有沒過的（紀錄在 ${OUT}）"
exit $FAIL
