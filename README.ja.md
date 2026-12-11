<p align="center"><img src="site/icon.png" width="96" height="96" alt="ccbar のアイコン"></p>

<h1 align="center">ccbar</h1>

<p align="center"><b>Claude Code の利用枠を、いつも目に入る場所に。</b><br>
Claude Code の 7 日枠をどれだけ使ったかを macOS のメニューバーに表示し、枠が回復したらすぐに知らせる小さなアプリです。</p>

<p align="center">
  <a href="https://github.com/hina-kura49/ccbar/releases/latest/download/CCBar-macos-universal.dmg"><b>macOS 版をダウンロード</b></a> ·
  <a href="https://hina-kura49.github.io/ccbar/">Web サイト</a> ·
  <a href="README.md">English</a> | 日本語
</p>

<p align="center">無料・オープンソース · macOS 13 以降 · Apple シリコン / Intel</p>

<p align="center"><b>はじめての人は <a href="https://hina-kura49.github.io/ccbar/guide.ja.html">使い方のページ</a> へ</b>（コードは書きません） · <a href="https://hina-kura49.github.io/ccbar/guide.html">Guide (English)</a></p>

![ccbar: メニューバーの消費率が上がり、メニューを開き、枠が回復すると通知が届く](docs/demo.gif)

## こんなときに

- **木曜の夜、大きなリファクタリングを始めるか迷うとき。** メニューバーに `7d 86%`、回復は土曜の朝。途中で止まらないよう、リファクタリングは土曜に回せます。
- **何日もかかる作業の配分を考えるとき。** 毎朝ひと目見るだけで、今のペースで足りるかがわかり、重い作業を週の中で散らせます。
- **枠が回復した瞬間に。** 通知ですぐにわかるので、`/usage` を何度も打って確かめなくて済みます。
- **締め切りの前に。** いつでも残りが見えるので、最後の修正のぶんを残しておけます。

## できること

- **いつでも見える**: メニューバーに `7d 59%` と出ます。押すと、回復する時刻と残り時間が見られます。
- **回復の通知**: 7 日枠が回復したら、macOS の通知で知らせます。
- **初期設定では何も送らない**: Claude Code が status line（画面下の状態表示）に渡すデータだけを使います。API を呼ばず、トークンも読みません。
- **ライブの使用量（任意）**: オンにすると、クラウドや Remote Control のセッションの分もすぐ数えます。
- **小さく静か**: ログイン時に起動し（切ることもできます）、邪魔をしません。

## ダウンロード

**[CCBar-macos-universal.dmg をダウンロード](https://github.com/hina-kura49/ccbar/releases/latest/download/CCBar-macos-universal.dmg)**（最新版。Apple シリコンと Intel の両方で動きます）。過去の版と、ファイルを確かめるための `SHA256SUMS` は [Releases](https://github.com/hina-kura49/ccbar/releases) にあります。同じアプリを zip にした `CCBar-macos-universal.zip`（単体の `ccbar` コマンド入り）もあります。

macOS 13 以降と、status line に利用枠の値が届く Claude Code の契約（Pro / Max）が必要です。

## インストール

1. **DMG を開いてドラッグする。** ダウンロードした DMG をダブルクリックします。開いた窓で、**CCBar** を隣の **Applications** フォルダへドラッグし、DMG を取り出します。（zip の場合は、解凍して **CCBar.app** を「アプリケーション」フォルダに移します。）
2. **開く。** 「アプリケーション」フォルダの CCBar を開きます。初回だけ、インターネットから入れたアプリを開いてよいか macOS が確かめるので、「開く」を押します。メニューバーに `7d --` が出ます。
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
- **Updated**: Claude Code から最後に値が届いてからの時間
- **今すぐ更新**（⌘R）・**ライブの使用量（すべてのセッション）**・**ログイン時に起動**・**使い方ガイド…**・**CCBar を終了**（⌘Q）（Mac の言語が日本語でないときは英語で出ます）

初めて起動すると、短い**使い方の案内**が開きます（Mac の言語に合わせて日本語か英語）。Claude Code が入っていてログインできているかを確かめ、ボタン 1 つでつなぎ（「**自動でつなぐ**」。先に `settings.json` を控え、「元に戻す」で戻せます）、メニューバーの見方を見せます。あとから「**使い方ガイド…**」でいつでも開けます。同じ手順を写真付きで [使い方のページ](https://hina-kura49.github.io/ccbar/guide.ja.html) にも載せています。

Claude Code に任せたいときは、[SETUP-WITH-CLAUDE.ja.md](SETUP-WITH-CLAUDE.ja.md) を渡して「これをやって」と言うだけです。

### ライブの使用量（任意）

クラウドのセッションと `claude remote-control` で始めたセッションでは status line が動きません。**Live Usage** をオンにすると、CCBar が 5 分ごとにアカウントの使用量を Claude にたずねるので、そうしたセッションの分もすぐ反映されます。

- Claude Code がキーチェーンに保存したログイン情報（`Claude Code-credentials`）を使います。更新や書き換えはしません。期限が切れていたら、Claude Code が更新するまで待ちます。
- 初回、macOS が `security` にこの項目の使用を許可するか聞くことがあります。「許可」か「常に許可」を押してください。
- Claude Code 自身が使っている、公開されていない取得先を使います。更新で使えなくなることがあり、その場合は status line の方式に戻ります。

**クラウドでしか Claude Code を使わないときは**、使い方の案内で「**ブラウザ（クラウド）やほかの端末で使う**」を選びます。ターミナルを開くのはログイン（`claude`）のための一度だけです。案内は status line をつなぐ手順を飛ばし、同意をもらってからライブの使用量をオンにします。ログインが無いと、メニューに「**Claude Code にログインだけしてください…**」と出ます（キーチェーンの項目があるかだけを調べ、中身は読みません）。くわしくは[使い方のページ](https://hina-kura49.github.io/ccbar/guide.ja.html#cloud)へ。

## プライバシー

- 初期設定では、API を呼ばず、OAuth トークンやキーチェーンも読みません。入力は Claude Code が status line に渡すデータだけで、ネットワークには何も送りません。
- **Live Usage** をオンにしたときだけ、キーチェーンから Claude Code のアクセストークンを読み、使用量をたずねるために Anthropic（`api.anthropic.com`）へ送ります。トークンは curl に標準入力で渡し、ccbar は保存せず、ほかの宛先には送りません。
- 保存するのは利用枠の値だけで、Mac の中に置きます。
- 案内は、Claude Code にログインしているかを、`~/.claude.json` にアカウントの項目があるかどうかだけで確かめます。トークンは読みません。
- 「**自動でつなぐ**」（`ccbar-cli connect`）は、`~/.claude/settings.json` を `settings.json.ccbar-backup` に控えてから `statusLine` を足します。JSON として正しくないファイルには触りません。「**元に戻す**」（`ccbar-cli disconnect`）で消えます。

## よくある質問

- **アプリに署名はある？** あります。CCBar.app は Developer ID で署名し、Apple の公証（Apple による安全確認）を受けているので、「開発元を確認できない」という警告は出ません。自分でビルドしたいときは、ソースはすべてここにあります。
- **メニューバーが `7d --` のまま。** まず Claude Code にログインできているかを確かめます。「使い方ガイド…」を開き、ログインのページに緑の ✓ があるか見ます。次のページで「つながりました」と出ているかを確かめ、Claude Code で何か送ります。値が出るのは利用枠の値が届く契約のときだけで、Claude Code が一度 status line を更新してからです。回復した直後の枠はしばらく値が届かないことがあります。
- **値が古い。** この Mac のターミナルで Claude Code を開いている間だけ値が更新されます。メニューの「Updated」で確かめられます。3 時間更新が無いと、メニューバーは `7d ≥41%` のように「少なくとも」の表示になります。上限はセッションをまたいで共通なので、実際はもっと多いかもしれないためです。
- **クラウドのセッションと Remote Control。** Web 版の Claude Code と、`claude remote-control` で始めたセッションでは status line が動かないため、値を送れません。使った分は同じ上限に数えられていて、次にこの Mac のターミナルのセッションが更新したときに反映されます。**Live Usage** をオンにすれば、すぐ数えられます。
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
