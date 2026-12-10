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

# GitHub Actions では注釈（::error:: / ::warning::）にも出す。予期しない失敗も、止まったコマンドを注釈に残す
# （行番号は出さない。macOS の bash 3.2 は if の中の失敗を「fi」の行として報告するので）
die() {
  [ -z "${GITHUB_ACTIONS:-}" ] || echo "::error::$*"
  echo "エラー: $*" >&2
  exit 1
}
warn() {
  [ -z "${GITHUB_ACTIONS:-}" ] || echo "::warning::$*"
  echo "注意: $*" >&2
}
if [ -n "${GITHUB_ACTIONS:-}" ]; then
  trap 'echo "::error::$(basename "$0") で失敗: $BASH_COMMAND"' ERR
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
  ASC_RC=0
  APPLE_ID="$(python3 -I scripts/asc-app-id.py "$ASC_KEY_ID" "$ASC_ISSUER_ID" "$ASC_KEY_PATH" "$BUNDLE_ID" 2> "$WORK/asc-app-id.err")" || ASC_RC=$?
  cat "$WORK/asc-app-id.err" >&2
  # 3 は理由が最後の 1 行にまとまっている（キーの問題なら ASC_APP_ID を入れても altool が同じキーで断られるので、勧めない）。
  # それ以外（Python のエラーなど）は最後の行を添える
  if [ "$ASC_RC" = 3 ]; then
    die "アプリの番号を調べられなかった: $(tail -n 1 "$WORK/asc-app-id.err")"
  elif [ "$ASC_RC" != 0 ]; then
    die "アプリの番号を調べられなかった（ASC_APP_ID で番号を直接指定してもいい）: $(tail -n 1 "$WORK/asc-app-id.err")"
  fi
  [ -n "$APPLE_ID" ] || die "App Store Connect に $BUNDLE_ID のアプリが見つからない（アプリを登録したか、API キーが合っているかを確かめて。ASC_APP_ID で番号を直接指定してもいい）"
fi
[[ "$APPLE_ID" =~ ^[0-9]+$ ]] || die "アプリの番号が数字ではない: $APPLE_ID"
echo "アップロード: $PKG → アプリ ${APPLE_ID}（$BUNDLE_ID ${VERSION} (${BUILD})）"

# 出力はそのままログに流しながらファイルにも取る（時間切れで止められても、どこまで進んだかがログに残るように）。
# 終了コードは || で受ける（ERR のトラップを鳴らさない）
{
  CODE=0
  xcrun altool --upload-package "$PKG" --platform macos \
    --apple-id "$APPLE_ID" --bundle-id "$BUNDLE_ID" \
    --bundle-version "$BUILD" --bundle-short-version-string "$VERSION" \
    --wait "${AUTH[@]}" 2>&1 || CODE=$?
  echo "$CODE" > "$WORK/altool.code"
} | tee "$WORK/altool.log"
OUT="$(cat "$WORK/altool.log")"
CODE="$(cat "$WORK/altool.code")"

# 判定は出力の印で決める。Xcode 26 の altool は
#   - 失敗しても終了コードが 0 のことがある
#   - 上げ終えても「ERROR:」の行（自分でやり直した通信エラーや、害のないログ）を出すことがある
#   - App Store Connect が受け取ったあと、--wait の待ち中に落ちて 0 以外で終わることがある
# ので、はっきりした失敗の印 → 成功の印 → 受け取り済みの状態 → それ以外は失敗、の順に見る
FIRST_ERR="$(grep -m 1 -E 'ERROR:|UPLOAD FAILED|Validation failed' <<< "$OUT" || true)"
# 失敗の理由として注釈に出す行。Xcode 26 の altool は失敗すると、まず中身のない「ERROR: [ContentDelivery.Uploader…]」を
# 出し、理由はあとの「ERROR: [altool…] Validation failed (409) …」に出す。なので [ ] のあとに文がある ERROR の行から、
# Validation failed → 害のない行（defaults の読み込み）とやり直した 5xx 以外 → 失敗の状態 → それでもなければ最初のエラーの行、
# 最後の行（落ちたときのメッセージなど）の順に選ぶ
ERR_TEXT="$(grep -E 'ERROR: \[[^]]*][[:space:]]*[^[:space:]]' <<< "$OUT" || true)"
REASON="$(grep -m 1 'Validation failed' <<< "$ERR_TEXT" || true)"
[ -n "$REASON" ] || REASON="$(grep -v -E 'Failed to get json from defaults|status code 5[0-9][0-9]|\(5[0-9][0-9]\)[[:space:]]*$' <<< "$ERR_TEXT" | sed -n 1p || true)"
[ -n "$REASON" ] || REASON="$(grep -E "Upload is in state '(FAILED|INVALID)'" <<< "$OUT" | tail -n 1 || true)"
[ -n "$REASON" ] || REASON="$(sed -n 1p <<< "$ERR_TEXT")"
[ -n "$REASON" ] || REASON="$FIRST_ERR"
[ -n "$REASON" ] || REASON="$(grep -v -E '^[[:space:]]*$' <<< "$OUT" | tail -n 1 || true)"
STATE="$(grep -o -E "Upload is in state '[A-Z_]+'" <<< "$OUT" | tail -n 1 | sed -E "s/.*'([A-Z_]+)'/\1/" || true)"
if grep -q -E 'UPLOAD FAILED|Validation failed' <<< "$OUT" || [ "$STATE" = FAILED ] || [ "$STATE" = INVALID ]; then
  die "アップロードに失敗（altool の終了コード ${CODE}${STATE:+・状態 ${STATE}}）: ${REASON:-（altool の出力なし）}"
fi
if grep -q -E 'UPLOAD SUCCEEDED with no errors|No errors uploading' <<< "$OUT"; then
  if [ "$CODE" != 0 ] || [ -n "$FIRST_ERR" ]; then
    warn "altool は成功と出したが、エラーの行か 0 以外の終了コード（${CODE}）もあった。TestFlight に出てくるか確かめて: ${FIRST_ERR:-（なし）}"
  fi
elif [ "$STATE" = PROCESSING ] || [ "$STATE" = VALID ] || [ "$STATE" = COMPLETE ]; then
  warn "App Store Connect は受け取った（状態 ${STATE}）が、altool の成功の印がない（終了コード ${CODE}）。やり直す前に App Store Connect の TestFlight にビルドがあるか見て: ${FIRST_ERR:-（エラーの行なし）}"
elif [ "$CODE" != 0 ] || [ -n "$FIRST_ERR" ]; then
  die "アップロードに失敗（altool の終了コード ${CODE}）: ${REASON:-（altool の出力なし）}"
else
  die "アップロードが成功したと確かめられない（altool の出力に成功の印がない）"
fi
DELIVERY="$(grep -E 'Delivery UUID' <<< "$OUT" | sed -n 1p || true)"
echo "上げた。App Store Connect で処理が終わると（数分〜数十分）TestFlight に出る"
[ -z "${GITHUB_ACTIONS:-}" ] || echo "::notice::TestFlight に上げた: $BUNDLE_ID ${VERSION} (${BUILD})${DELIVERY:+ ${DELIVERY}}"
