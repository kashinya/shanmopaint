#!/bin/bash
# 配布用の zip（既定は dev 版の dist/Paint98-dev.zip）を Apple の公証に出して、通ったら .app に証明（チケット）を貼り付け、zip を作り直す。
# 場所は APP_PATH / ZIP_PATH（scripts/build-app.sh が CI に渡す）で変えられる。
# 先に SIGN_IDENTITY（Developer ID Application）で署名してあること。
#
# 認証はどちらか：
#   App Store Connect API キー：NOTARY_API_KEY（.p8 の中身）, NOTARY_KEY_ID, NOTARY_ISSUER_ID
#   Apple ID：APPLE_ID, APPLE_APP_PASSWORD（App 用パスワード）, APPLE_TEAM_ID
set -euo pipefail
cd "$(dirname "$0")/.."

APP="${APP_PATH:-dist/Paint98 Dev.app}"
ZIP="${ZIP_PATH:-dist/Paint98-dev.zip}"
WORK="${RUNNER_TEMP:-$(mktemp -d)}"

auth=()
if [ -n "${NOTARY_API_KEY:-}" ] && [ -n "${NOTARY_KEY_ID:-}" ] && [ -n "${NOTARY_ISSUER_ID:-}" ]; then
  KEY_FILE="$WORK/AuthKey_${NOTARY_KEY_ID}.p8"
  printf '%s\n' "$NOTARY_API_KEY" > "$KEY_FILE"
  chmod 600 "$KEY_FILE"
  auth=(--key "$KEY_FILE" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER_ID")
  echo "公証の認証: App Store Connect API キー"
elif [ -n "${APPLE_ID:-}" ] && [ -n "${APPLE_APP_PASSWORD:-}" ] && [ -n "${APPLE_TEAM_ID:-}" ]; then
  auth=(--apple-id "$APPLE_ID" --password "$APPLE_APP_PASSWORD" --team-id "$APPLE_TEAM_ID")
  echo "公証の認証: Apple ID"
else
  echo "公証の認証情報がありません（NOTARY_API_KEY / NOTARY_KEY_ID / NOTARY_ISSUER_ID か APPLE_ID / APPLE_APP_PASSWORD / APPLE_TEAM_ID）" >&2
  exit 1
fi

# 署名が Developer ID ＋ハードンドランタイムか、出す前に確かめる（両方そろっていること）
SIG="$(codesign --display --verbose=2 "$APP" 2>&1 || true)"
if ! grep -q 'Authority=Developer ID Application' <<<"$SIG" || ! grep -q 'flags=.*runtime' <<<"$SIG"; then
  echo "Developer ID ＋ハードンドランタイムで署名されていません" >&2
  echo "$SIG" >&2
  exit 1
fi

echo "公証に出しています（数分かかります）…"
OUT="$WORK/notary-submit.json"
set +e
xcrun notarytool submit "$ZIP" "${auth[@]}" --wait --timeout 30m --output-format json > "$OUT"
CODE=$?
set -e
cat "$OUT"
ID="$(/usr/bin/python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("id",""))' "$OUT" 2>/dev/null || true)"
STATUS="$(/usr/bin/python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("status",""))' "$OUT" 2>/dev/null || true)"
if [ -n "$ID" ]; then
  # 通っても落ちても、Apple の判定ログを残す（警告が出ていれば読める）
  xcrun notarytool log "$ID" "${auth[@]}" "$WORK/notary-log.json" >/dev/null 2>&1 && cat "$WORK/notary-log.json" || true
fi
if [ $CODE -ne 0 ] || [ "$STATUS" != "Accepted" ]; then
  echo "::error::公証が通りませんでした（status=${STATUS:-不明}）" >&2
  exit 1
fi

# 証明を貼り付ける（ネットにつながっていない Mac でも開けるように）。
# 公証が通った直後は、証明がまだ配られていなくて失敗することがあるので何回か待つ
for i in 1 2 3 4 5 6; do
  if xcrun stapler staple "$APP"; then break; fi
  if [ "$i" = 6 ]; then echo "::error::証明の貼り付けに失敗しました" >&2; exit 1; fi
  echo "証明の貼り付けに失敗。30 秒待ってやり直します（$i/5）"
  sleep 30
done
xcrun stapler validate "$APP"
spctl --assess --type execute --verbose=4 "$APP"

rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
echo "公証済み: $ZIP"
