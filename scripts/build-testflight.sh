#!/bin/bash
# TestFlight（App Store Connect）に出す本番版を作って、上げる。
#   1. scripts/build-app.sh で本番版（jp.kashinya.paint98・App Sandbox 入り）を組み立てる
#   2. プロビジョニングプロファイルを埋め込み、配布用の証明書（Apple Distribution）で署名し直す
#   3. インストーラ用の証明書（Mac Installer Distribution）で署名した dist/Paint98.pkg にする
#   4. UPLOAD=1 なら App Store Connect に上げる（App Store Connect API キーで）
#
# 要るもの（CI ではシークレットから用意する。README の「TestFlight」を参照）
#   MAS_PROFILE         … プロビジョニングプロファイル（配布用「Mac App Store Connect」）のファイル
#   APP_IDENTITY        … 「Apple Distribution: …」の証明書（SHA-1 か名前）
#   INSTALLER_IDENTITY  … 「3rd Party Mac Developer Installer: …」（= Mac Installer Distribution）の証明書の名前
#   SIGN_KEYCHAIN       … 上の 2 つが入ったキーチェーン（省略時はふだんの検索順）
#   UPLOAD=1 のとき      ASC_KEY_ID / ASC_ISSUER_ID / ASC_KEY_PATH（App Store Connect API キーの .p8）
#   VERSION / BUILD_NUMBER … 1.2 / 57 など。BUILD_NUMBER はアップロードのたびに増やす
#
#   DRY_RUN=1 ./scripts/build-testflight.sh  … 証明書なしで手順だけ通す（アドホック署名・署名なしの .pkg。上げない）
set -euo pipefail
cd "$(dirname "$0")/.."

BUNDLE_ID="jp.kashinya.paint98"
APP="dist/Paint98.app"
PKG="dist/Paint98.pkg"
DRY_RUN="${DRY_RUN:-0}"
UPLOAD="${UPLOAD:-0}"

# GitHub Actions では注釈（::error::）にも出す。予期しない失敗も、止まったコマンドを注釈に残す
# （行番号は出さない。macOS の bash 3.2 は if の中の失敗を「fi」の行として報告するので）。
# ERR のトラップは関数の中では鳴らない（set -E は $(…) の中でも鳴って出力に混ざるので使わない）ので、
# 関数の中で失敗しうるところには自分で die を付ける
die() {
  [ -z "${GITHUB_ACTIONS:-}" ] || echo "::error::$*"
  echo "エラー: $*" >&2
  exit 1
}
if [ -n "${GITHUB_ACTIONS:-}" ]; then
  trap 'echo "::error::$(basename "$0") で失敗: $BASH_COMMAND"' ERR
fi
pb() { /usr/libexec/PlistBuddy -c "$1" "$2"; }
# 既にあっても上書きする
setkey() {
  pb "Delete :$2" "$1" > /dev/null 2>&1 || true
  pb "Add :$2 $3 $4" "$1" || die "$(basename "$1") に $2 を書き込めない"
}

if [ "$DRY_RUN" != 1 ]; then
  : "${MAS_PROFILE:?MAS_PROFILE（プロビジョニングプロファイル）が要る}"
  : "${APP_IDENTITY:?APP_IDENTITY（Apple Distribution の証明書）が要る}"
  : "${INSTALLER_IDENTITY:?INSTALLER_IDENTITY（Mac Installer Distribution の証明書）が要る}"
  if [ "$UPLOAD" = 1 ]; then
    : "${ASC_KEY_ID:?ASC_KEY_ID が要る}"
    : "${ASC_ISSUER_ID:?ASC_ISSUER_ID が要る}"
    : "${ASC_KEY_PATH:?ASC_KEY_PATH（.p8）が要る}"
  fi
fi

# 1. 本番版を組み立てる（CI の GITHUB_ENV は dev 版の場所のまま残す）
GITHUB_ENV= VARIANT=release ./scripts/build-app.sh
[ "$(pb "Print :CFBundleIdentifier" "$APP/Contents/Info.plist")" = "$BUNDLE_ID" ] || die "本番版の ID になっていない"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# 2. プロファイルを確かめて埋め込む
if [ "$DRY_RUN" = 1 ]; then
  TEAM_ID="${TEAM_ID:-ABCDE12345}"
  echo "（DRY_RUN: プロファイルなし・チーム ID は仮の ${TEAM_ID}）"
else
  security cms -D -i "$MAS_PROFILE" > "$WORK/profile.plist" 2> /dev/null || die "プロファイルが読めない: $MAS_PROFILE"
  PROFILE_NAME="$(pb "Print :Name" "$WORK/profile.plist" 2> /dev/null || true)"
  echo "プロファイル: ${PROFILE_NAME}"
  # 種類を先に見る（iOS 用などは App ID の書き方が違って、下で読めないので）。成否で判断する
  if PLATFORM="$(pb "Print :Platform:0" "$WORK/profile.plist" 2> /dev/null)"; then
    [ "$PLATFORM" = "OSX" ] || die "macOS 用のプロファイルではない（${PLATFORM}）。配布用の「Mac App Store Connect」で作り直して"
  fi
  if pb "Print :ProvisionedDevices" "$WORK/profile.plist" > /dev/null 2>&1; then
    die "開発用のプロファイル（Mac を指定してあるもの）になっている。配布用の「Mac App Store Connect」で作り直して"
  fi
  if [ "$(pb "Print :ProvisionsAllDevices" "$WORK/profile.plist" 2> /dev/null)" = "true" ]; then
    die "Developer ID 用のプロファイルになっている。配布用の「Mac App Store Connect」で作り直して"
  fi
  TEAM_ID="$(pb "Print :TeamIdentifier:0" "$WORK/profile.plist" 2> /dev/null)" || die "プロファイルにチーム ID（TeamIdentifier）がない"
  PROFILE_APP_ID="$(pb "Print :Entitlements:com.apple.application-identifier" "$WORK/profile.plist" 2> /dev/null)" \
    || die "プロファイルに macOS の App ID（com.apple.application-identifier）がない。配布用の「Mac App Store Connect」で作り直して"
  echo "プロファイルの App ID: ${PROFILE_APP_ID}"
  [ "$PROFILE_APP_ID" = "$TEAM_ID.$BUNDLE_ID" ] || die "プロファイルの App ID が $TEAM_ID.$BUNDLE_ID ではない: $PROFILE_APP_ID"
  # 署名に使う証明書がプロファイルに入っているか（違うと App Store Connect で ITMS-90284 になる）
  if [[ "$APP_IDENTITY" =~ ^[0-9A-Fa-f]{40}$ ]]; then
    WANT="$(tr 'a-f' 'A-F' <<< "$APP_IDENTITY")"
    FOUND=0
    COUNT=0
    PROFILE_SHAS=""
    while plutil -extract "DeveloperCertificates.$COUNT" raw -o - "$WORK/profile.plist" > "$WORK/cert.b64" 2> /dev/null; do
      SHA="$(base64 --decode < "$WORK/cert.b64" | shasum -a 1 | awk '{print toupper($1)}')"
      PROFILE_SHAS="${PROFILE_SHAS:+${PROFILE_SHAS} }${SHA}"
      if [ "$SHA" = "$WANT" ]; then FOUND=1; fi
      COUNT=$((COUNT + 1))
    done
    if [ "$COUNT" = 0 ]; then
      echo "（プロファイルの証明書を読めなかったので、証明書の突き合わせは飛ばす）"
    elif [ "$FOUND" != 1 ]; then
      die "署名に使う Apple Distribution 証明書（SHA-1 ${WANT}）がプロファイルに入っていない（プロファイルの証明書: ${PROFILE_SHAS}）。プロファイルを作り直すときにこの証明書を選ぶか、.p12 をプロファイルの証明書にして"
    fi
  fi
  cp "$MAS_PROFILE" "$APP/Contents/embedded.provisionprofile"
fi

# 3. Info.plist に、組み立てに使った Xcode と SDK を書く（Xcode で作ったアプリと同じ項目）
PLIST="$APP/Contents/Info.plist"
SDK_VERSION="$(xcrun --sdk macosx --show-sdk-version)"
SDK_BUILD="$(xcrun --sdk macosx --show-sdk-build-version)"
PLATFORM_VERSION="$(xcrun --sdk macosx --show-sdk-platform-version)"
XCODE_VERSION="$(xcodebuild -version | awk '/^Xcode /{print $2}')"
XCODE_BUILD="$(xcodebuild -version | awk '/^Build version /{print $3}')"
DT_XCODE="$(awk -F. '{printf "%02d%d%d", $1, $2, ($3 == "" ? 0 : $3)}' <<< "$XCODE_VERSION")"  # 26.6 → 2660、26.4.1 → 2641
echo "Xcode $XCODE_VERSION ($XCODE_BUILD) / macOS SDK $SDK_VERSION ($SDK_BUILD) / $(xcode-select -p)"
echo "SDKROOT=${SDKROOT-（なし）} TOOLCHAINS=${TOOLCHAINS-（なし）}"
# 実行ファイルに記録された SDK・最低 OS・アーキテクチャ（Intel + Apple シリコンの両方が要る）
xcrun vtool -show-build "$APP/Contents/MacOS/Paint98" | grep -E 'architecture|platform|minos|sdk' || true
ARCHS_OUT="$(lipo -archs "$APP/Contents/MacOS/Paint98")"
echo "アーキテクチャ: $ARCHS_OUT"
for a in arm64 x86_64; do
  grep -qw "$a" <<< "$ARCHS_OUT" || die "実行ファイルに $a が入っていない（App Store は Intel と Apple シリコンの両対応で出す）"
done
setkey "$PLIST" DTPlatformName string macosx
setkey "$PLIST" DTPlatformVersion string "$PLATFORM_VERSION"
setkey "$PLIST" DTPlatformBuild string "$XCODE_BUILD"
setkey "$PLIST" DTSDKName string "macosx$SDK_VERSION"
setkey "$PLIST" DTSDKBuild string "$SDK_BUILD"
setkey "$PLIST" DTXcode string "$DT_XCODE"
setkey "$PLIST" DTXcodeBuild string "$XCODE_BUILD"
setkey "$PLIST" DTCompiler string com.apple.compilers.llvm.clang.1_0
setkey "$PLIST" BuildMachineOSBuild string "$(sw_vers -buildVersion)"
plutil -lint "$PLIST" > /dev/null

# 4. サンドボックスの指定 + アプリの ID・チーム（プロファイルと揃える）で署名し直す。
#    拡張属性（ダウンロード由来の com.apple.quarantine など）が残っていると App Store Connect が受け付けないので全部消す
xattr -cr "$APP"
ENTS="$WORK/Paint98.entitlements"
cp Resources/Paint98.entitlements "$ENTS"
setkey "$ENTS" com.apple.application-identifier string "$TEAM_ID.$BUNDLE_ID"
setkey "$ENTS" com.apple.developer.team-identifier string "$TEAM_ID"
KC_ARGS=()
if [ -n "${SIGN_KEYCHAIN:-}" ]; then KC_ARGS=(--keychain "$SIGN_KEYCHAIN"); fi
if [ "$DRY_RUN" = 1 ]; then
  codesign --force --sign - --entitlements "$ENTS" "$APP"
else
  codesign --force --sign "$APP_IDENTITY" ${KC_ARGS[@]+"${KC_ARGS[@]}"} --entitlements "$ENTS" "$APP"
fi
codesign --verify --strict --verbose=2 "$APP"
SIGNED_ENTS="$(codesign -d --entitlements - --xml "$APP" 2> /dev/null)"
for k in com.apple.security.app-sandbox com.apple.application-identifier com.apple.developer.team-identifier; do
  grep -q "$k" <<< "$SIGNED_ENTS" || die "署名に $k が入っていない"
done

# 5. /Applications に入る .pkg にする（App Store / TestFlight はこの形で受け取る）
rm -f "$PKG"
if [ "$DRY_RUN" = 1 ]; then
  productbuild --component "$APP" /Applications "$PKG"
  # 予行演習の .pkg は署名なし。本番で使う「署名なし」の見分け方が、本物の pkgutil でも効くかをここで確かめる
  SIG="$(pkgutil --check-signature "$PKG" 2>&1 || true)"
  grep -q 'no signature' <<< "$SIG" || { echo "$SIG"; die "pkgutil の「署名なし」の出し方が想定と違う（build-testflight.sh の確かめ方を直す）"; }
else
  productbuild --component "$APP" /Applications --sign "$INSTALLER_IDENTITY" ${KC_ARGS[@]+"${KC_ARGS[@]}"} "$PKG"
  # 署名の中身はログに残すだけ。App Store 向けのインストーラ証明書はこの Mac で「信頼された配布用」ではないので、
  # pkgutil が 0 以外で終わることがある（署名できたかは productbuild の成否で決まっている）。署名なしだけは止める
  SIG="$(pkgutil --check-signature "$PKG" 2>&1 || true)"
  echo "$SIG"
  if grep -q 'no signature' <<< "$SIG"; then die ".pkg に署名が入っていない"; fi
fi
PAYLOAD="$(pkgutil --payload-files "$PKG")"
grep -q '^\./Paint98\.app/Contents/MacOS/Paint98$' <<< "$PAYLOAD" || die ".pkg の中にアプリが入っていない"
if [ "$DRY_RUN" != 1 ]; then
  grep -q '^\./Paint98\.app/Contents/embedded\.provisionprofile$' <<< "$PAYLOAD" || die ".pkg のアプリにプロファイルが入っていない"
fi
VERSION_OUT="$(pb "Print :CFBundleShortVersionString" "$PLIST")"
BUILD_OUT="$(pb "Print :CFBundleVersion" "$PLIST")"
NOTE=""
if [ "$DRY_RUN" = 1 ]; then NOTE="・署名なしの予行演習"; fi
SUMMARY="${PKG}（${BUNDLE_ID} ${VERSION_OUT} (${BUILD_OUT})・Xcode ${XCODE_VERSION} (${XCODE_BUILD})・SDK ${SDK_VERSION}・${ARCHS_OUT}${NOTE}）"
echo "できた: $SUMMARY"
[ -z "${GITHUB_ACTIONS:-}" ] || echo "::notice::できた: $SUMMARY"

# 6. App Store Connect に上げる
if [ "$UPLOAD" = 1 ] && [ "$DRY_RUN" != 1 ]; then
  # 失敗の注釈は upload-testflight.sh が出すので、ここでは重ねない（|| にすると ERR のトラップが鳴らない）
  ./scripts/upload-testflight.sh "$PKG" || exit $?
fi
