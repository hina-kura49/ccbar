<p align="center"><img src="site/icon.png" width="96" height="96" alt="ccbar のアイコン"></p>

<h1 align="center">ccbar</h1>

<p align="center"><b>Claude Code の利用枠を、いつも目に入る場所に。</b><br>
Claude Code の 7 日枠をどれだけ使ったかを macOS のメニューバーに表示し、枠が回復したらすぐに知らせる小さなアプリです。</p>

<p align="center">
  <a href="https://github.com/hina-kura49/ccbar/releases/latest/download/CCBar-macos-universal.zip"><b>macOS 版をダウンロード</b></a> ·
  <a href="https://hina-kura49.github.io/ccbar/">Web サイト</a> ·
  <a href="README.md">English</a> | 日本語
</p>

<p align="center">無料・オープンソース · macOS 13 以降 · Apple シリコン / Intel</p>

![ccbar: メニューバーの消費率が上がり、メニューを開き、枠が回復すると通知が届く](docs/demo.gif)

## こんなときに

- **木曜の夜、大きなリファクタリングを始めるか迷うとき。** メニューバーに `7d 86%`、回復は土曜の朝。途中で止まらないよう、リファクタリングは土曜に回せます。
- **何日もかかる作業の配分を考えるとき。** 毎朝ひと目見るだけで、今のペースで足りるかがわかり、重い作業を週の中で散らせます。
- **枠が回復した瞬間に。** 通知ですぐにわかるので、`/usage` を何度も打って確かめなくて済みます。
- **締め切りの前に。** いつでも残りが見えるので、最後の修正のぶんを残しておけます。

## できること

- **いつでも見える**: メニューバーに `7d 59%` と出ます。押すと、回復する時刻と残り時間が見られます。
- **回復の通知**: 7 日枠が回復したら、macOS の通知で知らせます。
- **API を呼ばない・トークンを読まない**: Claude Code が status line（画面下の状態表示）に渡すデータだけを使います。
- **小さく静か**: ログイン時に起動し（切ることもできます）、邪魔をしません。

## ダウンロード

**[CCBar-macos-universal.zip をダウンロード](https://github.com/hina-kura49/ccbar/releases/latest/download/CCBar-macos-universal.zip)**（最新版。Apple シリコンと Intel の両方で動きます）。過去の版と、ファイルを確かめるための `SHA256SUMS` は [Releases](https://github.com/hina-kura49/ccbar/releases) にあります。

macOS 13 以降と、status line に利用枠の値が届く Claude Code の契約（Pro / Max）が必要です。

## インストール

1. **解凍して移す。** zip をダブルクリックして解凍し、**CCBar.app** を「アプリケーション」フォルダに移します。
2. **開く（初回だけ）。** ccbar は無料で、Apple の署名を受けていないので、macOS が「開発元を確認できない」と警告します。CCBar.app を右クリックして「開く」を選び、もう一度「開く」を押すか、「システム設定 → プライバシーとセキュリティ」で CCBar の横の「このまま開く」を押します。メニューバーに `7d --` が出ます。
3. **Claude Code とつなぐ。** `~/.claude/settings.json` に次を足します（ファイルが無ければ作ります）。

   ```json
   {
     "statusLine": {
       "type": "command",
       "command": "/Applications/CCBar.app/Contents/MacOS/ccbar-cli tap"
     }
   }
   ```

   次に Claude Code が status line を更新すると、メニューバーに `7d 41%` のように出ます。

CCBar は初回の起動でログイン項目に登録されます。外したいときはメニューの「Launch at Login」を切ります。

## 使い方

メニューバーの表示を押すと、次が出ます。

- 消費率・回復する時刻・回復までの残り時間
- **Updated**: Claude Code から最後に値が届いた時刻
- **Refresh Now**（⌘R）・**Launch at Login**・**Quit CCBar**（⌘Q）

## プライバシー

- API は呼びません。OAuth トークンやキーチェーンも読みません。
- 入力は、Claude Code が status line に渡すデータだけです。保存するのは利用枠の値だけで、Mac の中に置きます。
- ネットワークには何も送りません。

## よくある質問

- **「開発元を確認できない」と出る。** 署名していない無料のアプリなので、そう出ます。一度だけ、右クリック →「開く」か、「システム設定 → プライバシーとセキュリティ」の「このまま開く」で開いてください。
- **メニューバーが `7d --` のまま。** 値が出るのは利用枠の値が届く契約のときだけで、Claude Code が一度 status line を更新してからです。回復した直後の枠はしばらく値が届かないことがあります。
- **値が古い。** Claude Code を閉じている間は値が更新されません。メニューの「Updated」で確かめられます。
- **もう別の status line を使っている。** 上の設定に置き換わります。今のものを残したいときは、自分のスクリプトから同じ JSON を `ccbar-cli tap` の stdin に渡してください。
- **5 時間枠は？** status line に値が届かないことが多いので表示しません。
- **Linux / Windows は？** メニューバーのアプリが AppKit を使うので、macOS だけです。

## アンインストール

メニューの「Quit CCBar」で終了し、`/Applications/CCBar.app` と `~/Library/Caches/ccbar` を消し、`~/.claude/settings.json` から `statusLine` の設定を消します。「システム設定 → 一般 → ログイン項目」に CCBar が残っていたら、そこでも外します。

## ソースからビルドする

開発者向けです。Rust と Xcode Command Line Tools を入れてから、

```sh
git clone https://github.com/hina-kura49/ccbar && cd ccbar
cargo install --path .        # ccbar コマンド
./app/build.sh --install      # /Applications/CCBar.app を作って起動
```

として、上の設定では `"command": "ccbar tap"` を使います。仕組み・コマンド・開発の手順は [DEVELOPMENT.md](DEVELOPMENT.md)（英語）にあります。

## ライセンス

[MIT](LICENSE)。同梱しているクレートのライセンスは [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) にあります。どちらも `CCBar.app` の中にも入れています。

ccbar は非公式のコミュニティのツールです。Anthropic とは提携しておらず、Anthropic の承認も受けていません。Claude と Claude Code は Anthropic の商標です。
