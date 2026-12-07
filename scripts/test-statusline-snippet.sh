#!/bin/bash
# statusline 連携の挙動テスト。HOME を一時ディレクトリに差し替えて実行するので
# 本物の ~/Library/Application Support/TokenDock には触れない。
#
# 使い方: scripts/test-statusline-snippet.sh [statusline スクリプト]
#   引数なし → scripts/statusline-snippet.sh を `input=$(cat)` だけの最小スクリプトに埋め込んで検査
#   引数あり → そのスクリプト（例: ~/.claude/statusline.sh）をそのまま検査
set -u

repo=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

if [ $# -ge 1 ]; then
  target=$1
else
  target="$work/statusline.sh"
  { echo '#!/bin/bash'; echo 'input=$(cat)'; cat "$repo/scripts/statusline-snippet.sh"; } > "$target"
fi

fails=0
pass() { echo "PASS: $1"; }
fail() { echo "FAIL: $1"; fails=$((fails + 1)); }

run() { # run <home> <input> → stdout を返す
  printf '%s' "$2" | HOME="$1" bash "$target"
}

dir_of() { echo "$1/Library/Application Support/TokenDock"; }

with_limits='{"model":{"display_name":"Opus"},"rate_limits":{"five_hour":{"used_percentage":28,"resets_at":1800003600}}}'
null_limits='{"model":{"display_name":"Opus"},"rate_limits":null}'
no_limits='{"model":{"display_name":"Opus"}}'
good='{"rate_limits":{"five_hour":{"used_percentage":5,"resets_at":1800000000}},"updated_at":1}'

# (a) rate_limits あり → 書き込まれる
h="$work/a"; mkdir -p "$h"
run "$h" "$with_limits" > /dev/null
f="$(dir_of "$h")/claude-limits.json"
if [ -f "$f" ] && [ "$(jq -c '.rate_limits.five_hour.used_percentage' "$f" 2>/dev/null)" = "28" ] \
   && jq -e '.updated_at | type == "number"' "$f" > /dev/null 2>&1; then
  pass "(a) rate_limits あり → ファイルに書かれる"
else
  fail "(a) rate_limits あり → ファイルに書かれる"
fi

# (b) rate_limits null / 欠落 → 既存ファイルはそのまま
for case_name in null missing; do
  h="$work/b-$case_name"; mkdir -p "$(dir_of "$h")"
  f="$(dir_of "$h")/claude-limits.json"
  printf '%s' "$good" > "$f"
  if [ "$case_name" = null ]; then in=$null_limits; else in=$no_limits; fi
  run "$h" "$in" > /dev/null
  if [ "$(cat "$f")" = "$good" ]; then
    pass "(b) rate_limits $case_name → 既存ファイルは変わらない"
  else
    fail "(b) rate_limits $case_name → 既存ファイルは変わらない (got: $(cat "$f"))"
  fi
done

# (c) 空入力 → 既存ファイルはそのまま、tmp ファイルも残らない
h="$work/c"; mkdir -p "$(dir_of "$h")"
f="$(dir_of "$h")/claude-limits.json"
printf '%s' "$good" > "$f"
run "$h" "" > /dev/null
leftover=$(find "$(dir_of "$h")" -name '*.tmp*' | wc -l | tr -d ' ')
if [ "$(cat "$f")" = "$good" ] && [ "$leftover" = 0 ]; then
  pass "(c) 空入力 → 既存ファイルはそのまま、tmp なし"
else
  fail "(c) 空入力 → 既存ファイルはそのまま、tmp なし (leftover=$leftover, got: $(cat "$f"))"
fi

# (c') 壊れた JSON → 既存ファイルはそのまま、tmp なし
h="$work/c2"; mkdir -p "$(dir_of "$h")"
f="$(dir_of "$h")/claude-limits.json"
printf '%s' "$good" > "$f"
run "$h" "{not json" > /dev/null
leftover=$(find "$(dir_of "$h")" -name '*.tmp*' | wc -l | tr -d ' ')
if [ "$(cat "$f")" = "$good" ] && [ "$leftover" = 0 ]; then
  pass "(c') 壊れた JSON → 既存ファイルはそのまま、tmp なし"
else
  fail "(c') 壊れた JSON → 既存ファイルはそのまま、tmp なし (leftover=$leftover)"
fi

# (d) スニペット部分は stdout に何も出さず、終了コード 0
if [ $# -lt 1 ]; then
  h="$work/d"; mkdir -p "$h"
  ok=1
  for in in "$with_limits" "$null_limits" "" "{not json"; do
    out=$(run "$h" "$in"); code=$?
    if [ -n "$out" ] || [ $code -ne 0 ]; then
      ok=0; echo "  input='$in' out='$out' code=$code"
    fi
  done
  if [ $ok = 1 ]; then pass "(d) stdout 空・終了コード 0"; else fail "(d) stdout 空・終了コード 0"; fi
fi

# (e) 同時実行 → 最終ファイルは壊れていない JSON、tmp も残らない
h="$work/e"; mkdir -p "$h"
for i in $(seq 1 20); do
  run "$h" "{\"rate_limits\":{\"five_hour\":{\"used_percentage\":$i,\"resets_at\":1800003600}}}" > /dev/null &
done
wait
f="$(dir_of "$h")/claude-limits.json"
leftover=$(find "$(dir_of "$h")" -name '*.tmp*' | wc -l | tr -d ' ')
if jq -e '.rate_limits.five_hour.used_percentage | type == "number"' "$f" > /dev/null 2>&1 && [ "$leftover" = 0 ]; then
  pass "(e) 20 並列 → 有効な JSON、tmp なし"
else
  fail "(e) 20 並列 → 有効な JSON、tmp なし (leftover=$leftover, got: $(cat "$f" 2>/dev/null))"
fi

echo "fails=$fails"
[ $fails -eq 0 ]
