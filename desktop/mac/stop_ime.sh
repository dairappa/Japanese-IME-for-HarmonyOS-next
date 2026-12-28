# 動いている IME を止める (install.sh・uninstall.sh が読み込む)。次に使うときに macOS が新しい版を起動する。
# pkill・pgrep は、ターミナルによっては「sysmond service not found」でプロセスの一覧を取れない (手元の Mac で起きた)。
# そのとき前の版が動き続けたので、ps で探して止め、止まったかも ps で確かめる
ime_pids() {
  list=$(ps -xo pid=,command=) || return 1
  printf '%s\n' "$list" | awk 'index($0, "Input Methods/ShuntiIME.app/Contents/MacOS/ShuntiIME") && !/awk/ { print $1 }'
}

stop_ime() {
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    pids=$(ime_pids) || break
    [ -n "$pids" ] || return 0
    kill -9 $pids 2>/dev/null || true
    sleep 0.2
  done
  echo "注意: 動いている前の版を止められませんでした。ログアウトしてログインし直すと、新しい版に替わります" >&2
}
