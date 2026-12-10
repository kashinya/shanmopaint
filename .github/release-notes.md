Windows 98 の「ペイント」風お絵かきアプリ（macOS 12 以降・Apple シリコン / Intel 両対応）。

これは **自前ビルド（dev 版）**です。名前は「ペイント 98 dev」、アイコンにオレンジの「DEV」の帯が付き、ID は `jp.kashinya.paint98.dev`。TestFlight / App Store 版（「ペイント 98」）とは別のアプリとして並べて入れられ、設定も別々です。

## 入れ方
1. 下の **Paint98-dev.zip** をダウンロードして開く（展開される）
2. `Paint98 Dev.app` を「アプリケーション」フォルダへ移動
3. 初回だけ：Apple の公証を受けていないので、そのままだと「開けません」と出る
   - macOS 14 以前：アプリを **右クリック →「開く」→「開く」**
   - macOS 15 以降：一度開こうとしたあと **システム設定 → プライバシーとセキュリティ →「このまま開く」**
   - ターミナルなら：`xattr -dr com.apple.quarantine "/Applications/Paint98 Dev.app"`

`selftest-*.png` と `report.txt` は、ビルドごとに CI の Mac で自動実行した動作テスト（クリップボード経由の貼り付け・コピー・文字入れ・保存）の結果です。
