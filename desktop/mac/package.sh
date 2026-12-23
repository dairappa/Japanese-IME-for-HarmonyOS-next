#!/bin/sh
# 配る .pkg を作る (/Library/Input Methods に入る)。
#   desktop/mac/package.sh [ビルドしたフォルダ (既定は desktop/build/mac)]
# 署名と公証をするとき (無ければ仮の署名のままで、ほかの Mac では開くときに警告が出る):
#   SIGN_APP="Developer ID Application: ..."  SIGN_PKG="Developer ID Installer: ..."
#   NOTARY_PROFILE=<xcrun notarytool store-credentials で作った名前>
set -eu
here=$(cd "$(dirname "$0")" && pwd)
build=$(cd "${1:-$here/../build/mac}" && pwd)
app="$build/ShuntiIME.app"
[ -f "$app/Contents/Resources/kkc_lex.bin" ] || { echo "$app がないか、辞書が入っていません" >&2; exit 1; }
version=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$app/Contents/Info.plist")
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/root"
ditto "$app" "$work/root/ShuntiIME.app"
if [ -n "${SIGN_APP:-}" ]; then   # 中のアプリから先に署名する
  for a in "$work/root/ShuntiIME.app/Contents/Applications/ShuntiSettings.app" "$work/root/ShuntiIME.app"; do
    codesign --force --options runtime --timestamp --sign "$SIGN_APP" "$a"
  done
fi
# ほかの場所にある同じアプリ (ビルドしたフォルダなど) へ入れてしまわないように
pkgbuild --analyze --root "$work/root" "$work/component.plist" >/dev/null
i=0
while /usr/libexec/PlistBuddy -c "Set :$i:BundleIsRelocatable false" "$work/component.plist" 2>/dev/null; do i=$((i + 1)); done
out="$build/shunti-ime-mac-$version.pkg"
set -- --root "$work/root" --component-plist "$work/component.plist" --scripts "$here/pkg-scripts" \
  --identifier com.shunti.inputmethod.ShuntiIME.pkg --version "$version" --install-location "/Library/Input Methods"
[ -z "${SIGN_PKG:-}" ] || set -- "$@" --sign "$SIGN_PKG"
pkgbuild "$@" "$out"
if [ -n "${NOTARY_PROFILE:-}" ]; then
  xcrun notarytool submit "$out" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$out"
fi
echo "作りました: $out"
