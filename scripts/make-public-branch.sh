#!/bin/bash
# 現在のブランチの「追跡しているファイルのツリー」だけを 1 コミットにまとめた
# 孤立（履歴なし）ブランチ public をローカルに作る。
#
# なぜ: この作業ブランチの過去のコミットには、開発中に使っていた個人の
# Apple Developer Team ID が残っている。履歴ごと GitHub へ push すると
# それも公開されてしまうため、公開用には「今のツリーだけ」を 1 コミットに
# した別ブランチを用意し、それを持ち主が自分の判断で push する。
#
# このスクリプトは:
#   - push しない
#   - 既存のブランチを削除・書き換えしない（public が既にあれば中断する）
#   - 未コミットの変更があれば中断する
#   - 終了時、元のブランチに戻っている（作業ツリーを切り替えないので常にそう）
#
# 使い方: scripts/make-public-branch.sh
# 公開するとき（持ち主が自分で判断して実行する）:
#   git push origin public:main
set -euo pipefail

repo=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo"

if [ -n "$(git status --porcelain)" ]; then
  echo "error: 未コミットの変更があります。先にコミットするか退避してください。" >&2
  exit 1
fi

if git show-ref --verify --quiet refs/heads/public; then
  echo "error: public ブランチが既に存在します。削除や上書きはしないので中断します。" >&2
  echo "  既存の public ブランチを確認してから、不要なら手動で削除してください。" >&2
  exit 1
fi

original_branch=$(git symbolic-ref --short -q HEAD || git rev-parse HEAD)

tmp_worktree=$(mktemp -d)

cleanup() {
  git worktree remove --force "$tmp_worktree" >/dev/null 2>&1 || true
  rm -rf "$tmp_worktree"
  git worktree prune >/dev/null 2>&1 || true
}
trap cleanup EXIT

# 現在の HEAD の「追跡しているファイルだけ」を一時的な worktree に展開する
# （この作業ツリーの未追跡ファイルは含まれない）。worktree は同じ .git を
# 共有するので、ここで作るブランチはそのままこのリポジトリのブランチになる。
git worktree add --detach "$tmp_worktree" HEAD >/dev/null

(
  cd "$tmp_worktree"
  git checkout --orphan public >/dev/null 2>&1
  git add -A
  # 公開用コミットのメタデータにもローカルの個人メールアドレスを残さない。
  GIT_AUTHOR_NAME=TokenDock GIT_AUTHOR_EMAIL=tokendock@users.noreply.github.com \
    GIT_COMMITTER_NAME=TokenDock GIT_COMMITTER_EMAIL=tokendock@users.noreply.github.com \
    git -c commit.gpgsign=false commit -q -m "TokenDock 1.0.0"
)

echo "public ブランチを作成しました（現在のブランチ: $original_branch のまま、push はしていません）。"
echo
echo "公開するときは、持ち主が自分の判断で以下を実行してください:"
echo "  git push <remote> public:main"
