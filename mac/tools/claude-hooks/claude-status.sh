#!/bin/bash
# Claude Code hook：記下這個 session 現在是 working／waiting／done、在做什麼，給 KnightNotch 看（島兩邊走的小騎士、卡片裡的清單）
# 做超過 30 秒才做完、或在等你按允許時，叫小騎士（KnightNotch）從動態島下面跳出來說
# 用法（settings.json 的 hooks）：claude-status.sh working|waiting|done|end   stdin＝hook 的 JSON
# 寫的檔：~/.cache/claude-status/<session>＝「狀態<TAB>時間<TAB>資料夾<TAB>在做什麼<TAB>標題來源<TAB>tty<TAB>終端機 app<TAB>在問什麼」，
#   來源 t＝transcript 裡的標題；tty、app 給 KnightNotch 點清單時跳到那個視窗；在問什麼＝等你時 Notification hook 的那句（不知道寫 -）
# 裝法：settings.json 的 hooks 指到這支（README「Claude 狀態」）

state="$1"
export PATH="$PATH:/opt/homebrew/bin:/usr/local/bin"   # Claude 帶來的 PATH 可能沒有 Homebrew 的 jq
dir="$HOME/.cache/claude-status"
# 這支在 repo 的 tools/claude-hooks/ 裡（可能經過連結），KnightNotch 在 repo 的 build/
src="$0"
while [ -L "$src" ]; do l=$(readlink "$src"); case "$l" in /*) src="$l" ;; *) src="$(dirname "$src")/$l" ;; esac; done
here=$(cd "$(dirname "$src")" && pwd)
# 在 app 裡（Contents/Resources）就叫旁邊的 MacOS/KnightNotch；在 repo 裡就叫 build/ 的
bunbun="$here/../MacOS/KnightNotch"
[ -x "$bunbun" ] || bunbun="$here/../../build/KnightNotch.app/Contents/MacOS/KnightNotch"
[ -n "$KNIGHTNOTCH_BIN" ] && bunbun="$KNIGHTNOTCH_BIN"
mkdir -p "$dir/.tmp"

input=$(cat)
sid=$(jq -r '.session_id // empty' <<<"$input")
[ -z "$sid" ] && exit 0
case "$sid" in */* | .*) exit 0 ;; esac   # 當檔名用，不准跑出資料夾
file="$dir/$sid"

if [ "$state" = "end" ]; then
  rm -f "$file"
  exit 0
fi

clean() { printf '%s' "$1" | tr '\t\r\n' '   '; }

# 先寫到旁邊再換過去，KnightNotch 不會讀到寫一半的檔（.tmp 是資料夾，它會跳過）
save() {
  local tmp
  tmp=$(mktemp "$dir/.tmp/$sid.XXXXXX") || return 1
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$@" "$tty" "$app" "$msg" > "$tmp" && mv -f "$tmp" "$file" && return 0
  rm -f "$tmp"
  return 1
}

# session 的名字 → Claude 自動取的標題（transcript 裡最後一筆不是空的）；寫到一半的那行跳過
transcript_title() {
  local tp
  tp=$(jq -r '.transcript_path // empty' <<<"$input")
  [ -f "$tp" ] || return 0
  grep -E '"type"[[:space:]]*:[[:space:]]*"(agent-name|ai-title)"' "$tp" | jq -nrR '
    def ok: (. // "") | gsub("[\t\r\n]"; " ") | select(test("\\S"));
    [inputs | fromjson? | select(.type == "agent-name" or .type == "ai-title")] as $a
    | ($a | map(select(.type == "agent-name") | .agentName | ok) | last)
      // ($a | map(select(.type == "ai-title") | .aiTitle | ok) | last)
      // empty'
}

# 這個 Claude 跑在哪個 tty：往上找第一個有終端機的（hook 是 claude 開的子程序）
tty="-" p=$PPID
for _ in $(seq 1 12); do
  [ -z "$p" ] || [ "$p" -le 1 ] && break
  t=$(ps -o tty= -p "$p" 2>/dev/null | tr -d ' ')
  [ -n "$t" ] && [ "$t" != "??" ] && tty="/dev/$t" && break
  p=$(ps -o ppid= -p "$p" 2>/dev/null | tr -d ' ')
done
# 哪個終端機 app：TERM_PROGRAM 比較可靠（Terminal 的 shell 經過 login，環境裡不一定有 bundle id）
case "$TERM_PROGRAM" in
  ghostty) app=com.mitchellh.ghostty ;;
  Apple_Terminal) app=com.apple.Terminal ;;
  iTerm.app) app=com.googlecode.iterm2 ;;
  *) app="${__CFBundleIdentifier:--}" ;;
esac

# 在問什麼：等你時 Notification hook 給的那句（例：Claude needs your permission to use Bash）
msg="-"
if [ "$state" = "waiting" ]; then
  msg=$(clean "$(jq -r '.message // empty | .[0:120]' <<<"$input")")
  [ -z "${msg// /}" ] && msg="-"
fi

# 每欄都不會是空的（tab 分隔，空欄會被 read 吃掉）
prev="" prev_ts=0 prev_proj="" prev_title="" prev_src="" prev_tty="" prev_app="" prev_msg=""
[ -f "$file" ] && IFS=$'\t' read -r prev prev_ts prev_proj prev_title prev_src prev_tty prev_app prev_msg < "$file"
[ -z "$prev_proj" ] && prev_proj="?"
# 這次查不到的沿用上次記的（不要用 - 蓋掉已知的）
[ "$tty" = "-" ] && [ -n "$prev_tty" ] && tty="$prev_tty"
[ "$app" = "-" ] && [ -n "$prev_app" ] && app="$prev_app"

# 狀態沒變就不寫（PostToolUse 每次用工具都會跑）；只有還沒讀到標題、或 tty／app 還沒記（舊格式）時補上，時間不動（做完通知要算做了多久）
if [ "$prev" = "$state" ]; then
  [ "$msg" = "-" ] && [ -n "$prev_msg" ] && msg="$prev_msg"
  same_term=0
  [ "$prev_tty" = "$tty" ] && [ "$prev_app" = "$app" ] && [ "$prev_msg" = "$msg" ] && same_term=1
  src=t
  if [ "$prev_src" = "t" ]; then
    [ "$same_term" = 1 ] && exit 0
    title="$prev_title"
  else
    title=$(transcript_title)
    if [ -z "$title" ]; then
      [ "$same_term" = 1 ] && exit 0
      title="$prev_title" src="${prev_src:-p}"
    fi
  fi
  [ -z "${title// /}" ] && exit 0
  # 掃 transcript 的時候別的 hook 可能已經換了狀態或收掉 session：沒變才寫
  cur="" cur_ts=""
  [ -f "$file" ] && IFS=$'\t' read -r cur cur_ts _ < "$file"
  [ "$cur" = "$prev" ] && [ "$cur_ts" = "$prev_ts" ] || exit 0
  save "$state" "$prev_ts" "$prev_proj" "$(clean "$title")" "$src"
  exit 0
fi

now=$(date +%s)
cwd=$(jq -r '.cwd // empty' <<<"$input")
proj=$(clean "${cwd##*/}")
[ -z "$proj" ] && proj="?"

# 在做什麼：transcript 裡的標題 → 這次問的第一行 → 上次記的 → 資料夾名
src=t
title=$(transcript_title)
[ -z "$title" ] && src=p && title=$(jq -r '.prompt // empty | split("\n")[0] | .[0:80]' <<<"$input")
[ -z "$title" ] && [ -n "$prev_title" ] && src="${prev_src:-p}" && title="$prev_title"
title=$(clean "$title")
[ -z "${title// /}" ] && src=p && title="$proj"     # 只有空白也算沒有（空欄會讓下次讀錯位）
save "$state" "$now" "$proj" "$title" "$src" || exit 0   # 沒寫成就別通知

# 通知用哪種語言：跟 KnightNotch 一樣（~/.knightnotch/config.json 的 language，不寫跟系統）
lang=$(jq -r '.language // empty' "$HOME/.knightnotch/config.json" 2>/dev/null)
[ -z "$lang" ] && lang=$(defaults read -g AppleLanguages 2>/dev/null | sed -n '2p' | tr -d ' "(,')
case "$lang" in zh*) done_t="${title} 做完了！" wait_t="${title} 在等你" sep="：" ;; *) done_t="${title} is done!" wait_t="${title} is waiting for you" sep=": " ;; esac

if [ -x "$bunbun" ]; then
  if [ "$state" = "done" ] && [ "$prev" = "working" ] && [ $((now - prev_ts)) -ge 30 ]; then
    "$bunbun" notify "$done_t" &
  elif [ "$state" = "waiting" ]; then
    if [ "$msg" != "-" ]; then
      "$bunbun" notify "${title}${sep}${msg}" &
    else
      "$bunbun" notify "$wait_t" &
    fi
  fi
fi
exit 0
