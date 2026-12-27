#!/bin/sh
# install.sh で入れた ShuntiIME.app を外す。設定・学習・ユーザー辞書 (~/Library/Application Support/shunti IME) は残す。
set -eu
rm -rf "$HOME/Library/Input Methods/ShuntiIME.app"
pkill -9 -U "$(id -u)" -f "Input Methods/ShuntiIME.app/Contents/MacOS/ShuntiIME" || true
echo "外しました。設定と学習は ~/Library/Application Support/shunti IME に残っています"
