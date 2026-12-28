#!/bin/bash
# 一次跑完所有自動檢查：島的測試（swift test），加上 DeskArt／DeskCore 跟 Windows 的 JavaScript 逐筆對照。
# 各項同時跑（房間的顯示卡對照一間房一個），全部跑完才照順序印結果。
# 要有 node。用法：tools/check-all.sh（在 mac/ 裡跑）
set -u
cd "$(dirname "$0")/.."
REPO=..
OUT=$(mktemp -d)
FAIL=0
ROOMS=5     # 顯示卡對照分成幾份（藍圖比這多也會全部分到）
step() { echo "== $1"; }
ok() { if [ "$1" -eq 0 ]; then echo "   通過"; else echo "   ✘ 沒過"; FAIL=1; fi; }

swift build -c release --product deskart-check >"$OUT/build.log" 2>&1 || { echo "deskart-check 編不過"; tail -20 "$OUT/build.log"; exit 1; }
CHECK=$(swift build -c release --product deskart-check --show-bin-path)/deskart-check

# 只裝 Command Line Tools（沒有 Xcode）時，swift test 有時不會自己帶上測試巨集的外掛路徑，編到一半說找不到 TestingMacros；直接指給它
PLUG=/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing
TESTARGS=(); [ -d "$PLUG" ] && TESTARGS=(-Xswiftc -plugin-path -Xswiftc "$PLUG")
swift test ${TESTARGS[@]+"${TESTARGS[@]}"} >"$OUT/test.log" 2>&1 & TEST=$!
(cd "$REPO" && node --test scripts/*.test.js) >"$OUT/node.log" 2>&1 & NODE=$!

# 一種對照：先錄 JavaScript 的，再拿 Swift 的比。跑不起來是 3
compare() {
    local kind=$1 D="$OUT/$1" JS=record-$1.js R=0 k P=()
    [ "$kind" = sprites ] && JS=record.js
    node "tools/deskart/$JS" "$REPO" "$D" >"$D/record.log" 2>&1 || return 3
    if [ "$kind" = sprites ]; then "$CHECK" "$D" >"$D/check.log" 2>&1; return $?; fi
    if [ "$kind" != room ]; then "$CHECK" "$kind" "$D" >"$D/check.log" 2>&1; return $?; fi
    for ((k = 0; k < ROOMS; k++)); do ROOM_PART=card/$k/$ROOMS "$CHECK" room "$D" >"$D/card-$k.log" 2>&1 & P+=($!); done
    ROOM_PART=main "$CHECK" room "$D" >"$D/main.log" 2>&1 || R=1
    for k in "${P[@]}"; do wait "$k" || R=1; done
    cat "$D"/card-*.log "$D/main.log" >"$D/check.log"
    return $R
}
KINDS=(sprites core merge iso room); PIDS=()
for kind in "${KINDS[@]}"; do mkdir -p "$OUT/$kind"; compare "$kind" & PIDS+=($!); done

step "島的測試"
wait $TEST; R=$?; grep -E "✘|Test run" "$OUT/test.log" | tail -5; ok $R
if [ "$R" -ne 0 ]; then grep -E 'error:|Expectation failed' "$OUT/test.log" | sort -u | head -40; fi

step "Windows 的測試（兩邊的字、圖示、顏色表也在這裡對）"
wait $NODE; R=$?; grep -E "^ℹ (pass|fail)" "$OUT/node.log"; ok $R
if [ "$R" -ne 0 ]; then grep -E "^not ok|✖" "$OUT/node.log" | head -20; fi

for i in "${!KINDS[@]}"; do
    kind=${KINDS[$i]}; D="$OUT/$kind"
    step "對照 $kind"
    wait "${PIDS[$i]}"; R=$?
    if [ $R -eq 3 ]; then echo "   ✘ 錄不起來"; tail -5 "$D/record.log"; FAIL=1; continue; fi
    if [ $R -ne 0 ]; then tail -25 "$D/check.log"; grep -h "✗" "$D/check.log"
    elif [ "$kind" = room ]; then grep -h "✓" "$D/check.log"; else tail -3 "$D/check.log"; fi
    ok $R
done

echo
[ $FAIL -eq 0 ] && echo "全部通過" || echo "有沒過的（紀錄在 ${OUT}）"
exit $FAIL
