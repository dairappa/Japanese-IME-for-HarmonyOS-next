#!/bin/sh
# ビルドした ShuntiIME.app を自分の ~/Library/Input Methods に入れて、入力ソースとして登録する (管理者の許可は要らない)。
#   desktop/mac/install.sh [ビルドしたフォルダ (既定は desktop/build/mac)]
set -eu
here=$(cd "$(dirname "$0")" && pwd)
app="${1:-$here/../build/mac}/ShuntiIME.app"
dest="$HOME/Library/Input Methods"
[ -d "$app" ] || { echo "$app がありません。先にビルドしてください" >&2; exit 1; }
[ -f "$app/Contents/Resources/kkc_lex.bin" ] && [ -f "$app/Contents/Resources/kkc_model.bin" ] || {
  echo "辞書とモデルが入っていません。python3 tools/fetch_ai_assets.py のあと、cmake からやり直してください" >&2; exit 1; }
first=1; [ ! -d "$dest/ShuntiIME.app" ] || first=0
mkdir -p "$dest"
pkill -x ShuntiIME || true   # 動いている前の版。次に使うときに macOS が新しい版を起動する
rm -rf "$dest/ShuntiIME.app"
ditto "$app" "$dest/ShuntiIME.app"
pkill -x ShuntiIME || true   # 入れ替えている間に、前の版がまた起動していることがある
"$dest/ShuntiIME.app/Contents/MacOS/ShuntiIME" --register || [ $? -eq 2 ]
echo "入れました: $dest/ShuntiIME.app"
if [ "$first" = 1 ]; then
  echo "初めて入れたとき: システム設定 → キーボード → 入力ソースの「編集…」→「＋」→「日本語」から「ひらがな (shunti IME)」を足してください。"
  echo "「英数 (shunti IME)」は足さなくてもかまいません (英数キーで ABC などに切り替わります)。"
  echo "一覧に出なければ、ログアウトしてログインし直してください。"
fi
