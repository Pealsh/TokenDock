# ~/.claude/statusline.sh の `input=$(cat)` の直後にそのまま貼り付ける。
# rate_limits が null / 欠落（セッション開始直後など）や空入力のときは書かない（前の値を残す）。
# tmp 名に PID を付けて同時実行でも混ざらないようにする。
# 失敗（mkdir/jq/mv）は無視し、stdout には何も出さない。既存のステータスライン表示には影響しない。
{
  tokendock_dest="$HOME/Library/Application Support/TokenDock/claude-limits.json"
  tokendock_tmp="$tokendock_dest.tmp.$$"
  mkdir -p "${tokendock_dest%/*}" \
    && printf '%s' "$input" \
       | jq -ce 'select(.rate_limits != null) | {rate_limits, updated_at: now}' > "$tokendock_tmp" \
    && mv "$tokendock_tmp" "$tokendock_dest" \
    || rm -f "$tokendock_tmp"
} 2>/dev/null || true
