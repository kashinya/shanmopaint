# ペイント 98

Windows 98 の「ペイント」を Mac で。Swift + AppKit のネイティブアプリです（Electron などは使っていません）。

## できること

- **クリップボードから貼り付け（⌘V）**
  - 新規のまっさらなキャンバスに貼ると、キャンバスが**画像とぴったり同じ大きさ**になる。そのまま編集・保存できる
  - 画像がキャンバスより大きいときは、キャンバスを広げて左上に置く
  - キャンバスの方が広いときは画像が浮いた状態で置かれる。**ドラッグか矢印キー**（shift で 10 ピクセルずつ）で位置を決めて、外側をクリックか return で確定
  - **位置を指定して貼り付け…（⇧⌘V）**：座標の入力か、9 か所（左上・中央・右下など）のボタンで位置を決める
  - **新規画像として貼り付け（⌥⌘V）**：クリップボードの画像をそのまま新しいキャンバスにする
  - スクリーンショット、ブラウザでコピーした画像、Finder でコピーした画像ファイルに対応
- **コピー（⌘C）・切り取り（⌘X）**：範囲選択・自由選択で選んだ部分。選択していなければ画像全体をコピー
- **文字入れ**：ドラッグで枠を作るかクリックして入力。日本語入力 OK。フォント・サイズ・太字・斜体・下線を「フォント」パネルで変更。「なめらか」をオフにすると Win98 風のギザギザ文字。背景は不透明・透明を選べる
- **Skitch ツールバー**（ウインドウ上部。ペイントの道具箱とは別）
  - 矢印・文字・四角（角の丸い太枠）・スタンプ（✕ ✓ ? ! ★ ♥）。どれも白ふち＋影
  - 色は Skitch 専用の 8 色（最初はビビッとな赤 #EB456E）。太さ・文字の大きさ・スタンプの種類もここで
  - 置いたものは絵の上に乗った「部品」のまま残る。Skitch の道具でクリックすればいつでも選び直して、つまみで形・大きさ、ドラッグで移動、色・太さの変更、delete で削除
  - 文字はダブルクリック（Skitch の文字ツールならクリック）で打ち直せる
  - 太さは 細・中・太・極太・超極太 の 5 段階
  - 保存・コピーでは部品を重ねて書き出す（保存したファイルを開き直すと部品は絵に焼き込まれている）。イメージ メニューの「Skitch の部品を画像に焼き込む」で自分で焼き込むこともできる
- 道具 16 種：自由選択・範囲選択・消しゴム（右ドラッグでカラー消しゴム）・塗りつぶし・色の選択・拡大・鉛筆・ブラシ（4 形状×3 サイズ）・エアブラシ・テキスト・直線・曲線・四角形・多角形・楕円・角の丸い四角形
- 選択範囲：移動、option+ドラッグで複製、ハンドルで伸縮、透明モード（背景色を透かす）、選択範囲でトリミング
- イメージ：反転と回転、伸縮、色の反転、キャンバスのサイズ（右下の青い点のドラッグでも可）、イメージのクリア
- 拡大縮小は 10%〜3200%：⌘＋／⌘− で細かく（100% の前後は 10% 刻み）、トラックパッドのピンチ、⌘（option）＋スクロール、⌘0 で 100%、⌘9 でウインドウに合わせる。ステータスバーの倍率をクリックすると倍率を選べる。4 倍以上でグリッド
- 元に戻す／やり直し（80 回）
- 保存：PNG / JPEG / BMP / GIF / TIFF。画像ファイルをウインドウにドロップで開く（option+ドロップでその位置に貼り付け）

## 入れ方（版は 2 つ）

| | ふだん使い：**ペイント 98** | 試し用：**ペイント 98 dev** |
| --- | --- | --- |
| 入手 | TestFlight（下の「TestFlight に出す」） | [Releases](../../releases/latest) の `Paint98-dev.zip`、または自分でビルド |
| バンドル ID | `jp.kashinya.paint98` | `jp.kashinya.paint98.dev` |
| ファイル名 | `Paint98.app` | `Paint98 Dev.app` |
| 見分け方 | ふつうのアイコン | アイコンにオレンジの「DEV」の帯、ウインドウのタイトルに「dev」 |
| サンドボックス | あり（App Store の決まり） | なし |
| 設定・ウインドウの位置 | dev 版とは別 | 本番版とは別 |

ID が違うので同じ Mac に並べて入れられ、dev 版を入れ直しても本番版は上書きされません。
設定（貼り付けでキャンバスを合わせるか、ウインドウの位置など）も別々に保存されます。
画像ファイルとクリップボードはどちらからも同じものが見えます（開く・保存するのは自分で選んだファイルだけ）。

dev 版：`Paint98-dev.zip` を展開して `Paint98 Dev.app` を「アプリケーション」へ。
公証済みのビルド（Releases のタイトルに「公証済み」）はそのまま開けます。公証なしのビルドは、初回だけ次のどれかが必要です。

- macOS 14 以前：アプリを右クリック →「開く」→「開く」
- macOS 15 以降：一度開こうとしたあと、システム設定 → プライバシーとセキュリティ →「このまま開く」
- ターミナル：`xattr -dr com.apple.quarantine "/Applications/Paint98 Dev.app"`

以前の Releases から入れた `Paint98.app`（ID が本番版と同じ `jp.kashinya.paint98`）が残っていたら、TestFlight 版を入れる前に消してください。

## Apple の公証を有効にする（CI）

GitHub のリポジトリに下のシークレットを登録すると、CI が dev 版を Developer ID で署名して Apple の公証に出し、
通ったものを Releases に置きます（ダウンロードしてそのまま開けるようになります）。登録していなければ、今までどおりアドホック署名です。

必要なもの：Apple Developer Program（有料）のアカウント

1. **Developer ID Application 証明書**を作る（Xcode → 設定 → アカウント → 証明書を管理 →「＋」→ Developer ID Application）
2. キーチェーンアクセスでその証明書（秘密鍵ごと）を `.p12` で書き出す（パスワードを付ける）
3. **App Store Connect API キー**を作る（App Store Connect → ユーザとアクセス → 統合 → App Store Connect API → チームキー、アクセス：Developer）。
   `.p8` ファイル、キー ID、Issuer ID を控える
4. GitHub の shanmopaint → Settings → Secrets and variables → Actions → **New repository secret** で 5 つ登録

| 名前 | 中身 |
| --- | --- |
| `MACOS_CERT_P12` | `.p12` を base64 にしたもの（`base64 -i 証明書.p12 \| pbcopy` でコピー） |
| `MACOS_CERT_PASSWORD` | `.p12` に付けたパスワード |
| `NOTARY_API_KEY` | `.p8` ファイルの中身（`-----BEGIN PRIVATE KEY-----` から全部） |
| `NOTARY_KEY_ID` | API キーのキー ID |
| `NOTARY_ISSUER_ID` | Issuer ID |

API キーの代わりに Apple ID でもできます：`APPLE_ID`、`APPLE_APP_PASSWORD`（appleid.apple.com で作る App 用パスワード）、`APPLE_TEAM_ID`。

登録したら main に push するか、Actions から build を手動で実行すると、公証済みのビルドが Releases に出ます（タイトルに「公証済み」と付きます）。

## 自分でビルドする

Xcode か Command Line Tools が入った Mac で:

```sh
./scripts/build-app.sh                  # dev 版（Apple シリコン + Intel 両対応）→ dist/Paint98 Dev.app
ARCHS=arm64 ./scripts/build-app.sh      # 自分の Mac 用だけ（速い）
CONFIG=debug ./scripts/build-app.sh     # 最適化なし（デバッグ用）
open "dist/Paint98 Dev.app"
```

`VARIANT=release` を付けると本番版（`jp.kashinya.paint98`・サンドボックス入り）の `dist/Paint98.app` になります。
TestFlight に出すときは `scripts/build-testflight.sh` がこれを配布用に署名して `.pkg` にします。

## 構成

| 場所 | 中身 |
| --- | --- |
| `Sources/PaintCore` | 描画・道具・選択範囲・貼り付けのルール・元に戻す。UI に依存しない純粋な Swift（Linux でもテストできる） |
| `Sources/Paint98` | AppKit のアプリ本体（ウインドウ、メニュー、クリップボード、文字入れ、ファイル入出力） |
| `Tests/PaintCoreTests` | PaintCore の単体テスト |
| `.github/workflows/build.yml` | push ごとに Mac でテスト → dev 版のビルド → 自己テスト（dev 版と、サンドボックスに入れた本番版の両方）→ Releases に `latest` として公開 |

自己テスト（`Paint98 --selftest <出力先>`）は本物のウインドウとクリップボードを使って、貼り付け・コピー・文字入れ・保存を一通り試し、画面のスナップショットを書き出します。
