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
# 動いている前の版を止める。次に使うときに macOS が新しい版を起動する。
# 終わるように頼んでも残ることがあった (手元の Mac で、入れ替えた後も前の版が動き続けた) ので、強く止めて確かめる
stop_ime() {
  bin="Input Methods/ShuntiIME.app/Contents/MacOS/ShuntiIME"
  pkill -9 -U "$(id -u)" -f "$bin" || true
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    pgrep -U "$(id -u)" -f "$bin" >/dev/null || return 0
    sleep 0.2
  done
  echo "前の版の IME を止められませんでした。ログアウトしてログインし直してください" >&2
}
stop_ime
rm -rf "$dest/ShuntiIME.app"
ditto "$app" "$dest/ShuntiIME.app"
stop_ime   # 入れ替えている間に、前の版がまた起動していることがある
"$dest/ShuntiIME.app/Contents/MacOS/ShuntiIME" --register || [ $? -eq 2 ]
echo "入れました: $dest/ShuntiIME.app"
if [ "$first" = 1 ]; then
  echo "初めて入れたとき: システム設定 → キーボード → 入力ソースの「編集…」→「＋」→「日本語」から「ひらがな (shunti IME)」を足してください。"
  echo "「英数 (shunti IME)」は足さなくてもかまいません (英数キーで ABC などに切り替わります)。"
  echo "一覧に出なければ、ログアウトしてログインし直してください。"
fi
