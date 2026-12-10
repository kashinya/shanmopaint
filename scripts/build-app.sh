#!/bin/bash
# アプリを組み立てて dist/ に置く（macOS + Xcode / Command Line Tools が必要）。
#
# 作り分け（VARIANT）
#   dev（既定）… 自前ビルド。GitHub の Releases に出る版もこれ。
#                ID は jp.kashinya.paint98.dev、名前は「ペイント 98 dev」、アイコンにオレンジの「DEV」の帯、
#                ファイルは dist/Paint98 Dev.app と dist/Paint98-dev.zip。
#                TestFlight / App Store 版と同じ Mac に並べて入れられる（設定・ウインドウの位置なども別々）
#   release   … TestFlight / App Store 用。ID は jp.kashinya.paint98、名前は「ペイント 98」、
#                App Sandbox 入り（Resources/Paint98.entitlements）。ファイルは dist/Paint98.app
#                （アップロード用の .pkg は scripts/build-testflight.sh で作る）
#
#   ./scripts/build-app.sh                      → dev 版（Apple シリコン + Intel 両対応）
#   ARCHS=arm64 ./scripts/build-app.sh          → 自分の Mac 用だけ（速い）
#   CONFIG=debug ./scripts/build-app.sh         → 最適化なし（デバッグしやすいが、塗りつぶしなどが遅い）
#   VARIANT=release ./scripts/build-app.sh      → 本番版の .app（ふつうは CI の TestFlight の工程で使う）
#   SIGN_IDENTITY="Developer ID Application: …" → Developer ID で署名（公証の前段。dev 版の配布用）
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${VERSION:-1.0}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
ARCHS="${ARCHS:-arm64 x86_64}"
CONFIG="${CONFIG:-release}"
VARIANT="${VARIANT:-dev}"

case "$VARIANT" in
  dev)
    BUNDLE_ID="jp.kashinya.paint98.dev"
    APP_NAME="ペイント 98 dev"
    APP_FILE="Paint98 Dev"
    ZIP_NAME="Paint98-dev.zip"
    ICON_FLAGS=(--dev)
    ;;
  release)
    BUNDLE_ID="jp.kashinya.paint98"
    APP_NAME="ペイント 98"
    APP_FILE="Paint98"
    ZIP_NAME="Paint98.zip"
    ICON_FLAGS=()
    ;;
  *)
    echo "VARIANT は dev か release: $VARIANT" >&2
    exit 1
    ;;
esac
case "$CONFIG" in
  release|debug) ;;
  *) echo "CONFIG は release か debug: $CONFIG" >&2; exit 1 ;;
esac

args=()
for a in $ARCHS; do args+=(--arch "$a"); done

swift build -c "$CONFIG" "${args[@]}"
BIN_DIR="$(swift build -c "$CONFIG" "${args[@]}" --show-bin-path)"

APP="dist/$APP_FILE.app"
ZIP="dist/$ZIP_NAME"
rm -rf "$APP" "$ZIP" dist/AppIcon.iconset
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/Paint98" "$APP/Contents/MacOS/Paint98"
sed -e "s|@VERSION@|$VERSION|" -e "s|@BUILD@|$BUILD_NUMBER|" \
    -e "s|@BUNDLE_ID@|$BUNDLE_ID|" -e "s|@APP_NAME@|$APP_NAME|g" \
    Resources/Info.plist > "$APP/Contents/Info.plist"
plutil -lint "$APP/Contents/Info.plist" > /dev/null

swift scripts/make-icon.swift dist/AppIcon.iconset ${ICON_FLAGS[@]+"${ICON_FLAGS[@]}"}
iconutil -c icns dist/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf dist/AppIcon.iconset

if [ "$VARIANT" = "release" ]; then
  # 本番版は App Sandbox 入り（App Store / TestFlight の決まり）。ここではアドホック署名だけで、
  # TestFlight に出すときは scripts/build-testflight.sh が配布用の証明書とプロファイルで署名し直す
  codesign --force --sign - --entitlements Resources/Paint98.entitlements "$APP"
elif [ -n "${SIGN_IDENTITY:-}" ]; then
  # Developer ID で署名（公証にはハードンドランタイムとタイムスタンプが要る）
  echo "署名: $SIGN_IDENTITY"
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP"
  codesign --verify --strict --verbose=2 "$APP"
else
  # 証明書がないときはアドホック署名だけ（署名なしだと Apple シリコンで起動できない）
  codesign --force --sign - "$APP"
fi

(cd dist && ditto -c -k --keepParent "$APP_FILE.app" "$ZIP_NAME")

# CI の後の工程が場所を知れるように
if [ -n "${GITHUB_ENV:-}" ]; then
  {
    echo "APP_PATH=$APP"
    echo "ZIP_PATH=$ZIP"
    echo "APP_FILE=$APP_FILE"
  } >> "$GITHUB_ENV"
fi
echo "できた（${VARIANT}・${BUNDLE_ID}）: ${APP} / ${ZIP}"
