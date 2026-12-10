#!/bin/bash
# 署名済みの .pkg を App Store Connect（TestFlight）に上げる。scripts/build-testflight.sh から呼ばれる。
#   ./scripts/upload-testflight.sh dist/Paint98.pkg
#   ./scripts/upload-testflight.sh --check dist/Paint98.pkg … 上げずに、.pkg の中身（ID・バージョン）を読むところまで
#
# 要るもの
#   ASC_KEY_ID / ASC_ISSUER_ID … App Store Connect API キーのキー ID と Issuer ID
#   ASC_KEY_PATH              … そのキーの .p8 ファイル
#   ASC_APP_ID（任意）          … App Store Connect のアプリの番号（アプリのページの URL の …/apps/1234567890/…）。
#                                なければ API キーで bundle ID から調べる
set -euo pipefail
cd "$(dirname "$0")/.."

CHECK_ONLY=0
if [ "${1:-}" = "--check" ]; then CHECK_ONLY=1; shift; fi
PKG="${1:?アップロードする .pkg を指定して}"
BUNDLE_ID="jp.kashinya.paint98"
if [ "$CHECK_ONLY" != 1 ]; then
  : "${ASC_KEY_ID:?ASC_KEY_ID が要る}"
  : "${ASC_ISSUER_ID:?ASC_ISSUER_ID が要る}"
  : "${ASC_KEY_PATH:?ASC_KEY_PATH（.p8）が要る}"
fi

# GitHub Actions では注釈（::error::）にも出す。予期しない失敗も、どの行で止まったかを注釈に残す
die() {
  [ -z "${GITHUB_ACTIONS:-}" ] || echo "::error::$*"
  echo "エラー: $*" >&2
  exit 1
}
if [ -n "${GITHUB_ACTIONS:-}" ]; then
  trap 'echo "::error::$(basename "$0") の $LINENO 行目で失敗: $BASH_COMMAND"' ERR
fi

# .pkg の中のアプリから、バージョンとビルド番号を読む（Info.plist と食い違わないように）
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
pkgutil --expand-full "$PKG" "$WORK/pkg" > /dev/null
INFO="$(find "$WORK/pkg" -path '*/Paint98.app/Contents/Info.plist' | sed -n 1p)"
[ -n "$INFO" ] || die ".pkg の中に Paint98.app が見つからない"
pb() { /usr/libexec/PlistBuddy -c "Print :$1" "$INFO"; }
[ "$(pb CFBundleIdentifier)" = "$BUNDLE_ID" ] || die ".pkg のアプリの ID が $BUNDLE_ID ではない"
VERSION="$(pb CFBundleShortVersionString)"
BUILD="$(pb CFBundleVersion)"
if [ "$CHECK_ONLY" = 1 ]; then
  echo "上げる前の確認だけ: $BUNDLE_ID ${VERSION} (${BUILD})"
  exit 0
fi

# altool は「AuthKey_<キー ID>.p8」という名前のファイルを API_PRIVATE_KEYS_DIR から探す
mkdir -p "$WORK/private_keys"
cp "$ASC_KEY_PATH" "$WORK/private_keys/AuthKey_${ASC_KEY_ID}.p8"
export API_PRIVATE_KEYS_DIR="$WORK/private_keys"
AUTH=(--api-key "$ASC_KEY_ID" --api-issuer "$ASC_ISSUER_ID")

# アプリの番号（Apple ID）。似た ID のアプリがあると altool が取り違えることがあるので、必ず指定して上げる。
# 指定がなければ App Store Connect API で bundle ID から調べる（API キーで JWT を作って GET /v1/apps）
APPLE_ID="${ASC_APP_ID:-}"
if [ -z "$APPLE_ID" ]; then
  APPLE_ID="$(python3 -I scripts/asc-app-id.py "$ASC_KEY_ID" "$ASC_ISSUER_ID" "$ASC_KEY_PATH" "$BUNDLE_ID")"
  [ -n "$APPLE_ID" ] || die "App Store Connect に $BUNDLE_ID のアプリが見つからない（アプリを登録したか、API キーが合っているかを確かめて。ASC_APP_ID で番号を直接指定してもいい）"
fi
[[ "$APPLE_ID" =~ ^[0-9]+$ ]] || die "アプリの番号が数字ではない: $APPLE_ID"
echo "アップロード: $PKG → アプリ ${APPLE_ID}（$BUNDLE_ID ${VERSION} (${BUILD})）"

set +e
OUT="$(xcrun altool --upload-package "$PKG" --platform macos \
  --apple-id "$APPLE_ID" --bundle-id "$BUNDLE_ID" \
  --bundle-version "$BUILD" --bundle-short-version-string "$VERSION" \
  --wait "${AUTH[@]}" 2>&1)"
CODE=$?
set -e
echo "$OUT"
# Xcode 26 の altool は失敗しても終了コードが 0 のことがあるので、出力も見る
# （成功なら「UPLOAD SUCCEEDED with no errors」、失敗は「ERROR:」の行が出る）
if [ "$CODE" -ne 0 ] || grep -q -E 'ERROR:|UPLOAD FAILED|Validation failed' <<< "$OUT"; then
  die "アップロードに失敗（altool の終了コード ${CODE}）"
fi
if ! grep -q -E 'UPLOAD SUCCEEDED with no errors|No errors uploading' <<< "$OUT"; then
  die "アップロードが成功したと確かめられない（altool の出力に成功の印がない）"
fi
DELIVERY="$(grep -E 'Delivery UUID' <<< "$OUT" | sed -n 1p || true)"
echo "上げた。App Store Connect で処理が終わると（数分〜数十分）TestFlight に出る"
[ -z "${GITHUB_ACTIONS:-}" ] || echo "::notice::TestFlight に上げた: $BUNDLE_ID ${VERSION} (${BUILD}) ${DELIVERY}"
