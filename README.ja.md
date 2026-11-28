# ccbar

[![CI](https://github.com/hina-kura49/ccbar/actions/workflows/ci.yml/badge.svg)](https://github.com/hina-kura49/ccbar/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

[English](README.md) | 日本語

Claude Code の **7 日枠の消費率** を macOS のメニューバーに常に表示し、枠が回復したら通知する小さなアプリです。

![ccbar: メニューバーの消費率が上がり、メニューを開き、枠が回復すると通知が届く](docs/demo.gif)

## できること

- **いつでも見える**: メニューバーに `7d 59%` と出るので、`/usage` を打って確かめなくて済みます。
- **回復の通知**: 7 日枠が回復したら、macOS の通知で知らせます。
- **API を呼ばない・トークンを読まない**: Claude Code が status line（画面下の状態表示）に渡す JSON だけを使います。
- **小さく静か**: Rust のコマンドと、100 行ほどの Swift のアプリだけです。ログイン時に起動します（切ることもできます）。

5 時間枠は値が届かないことが多いので表示しません。

## 仕組み

```
Claude Code ──(status line の JSON を stdin へ)──▶ ccbar tap ──▶ ~/Library/Caches/ccbar/state.json
                                                                            │
          メニューバー ◀── CCBar.app ◀── ccbar show（30 秒ごと）◀───────────┘
                                              └──▶ 回復の通知
```

| コマンド | 役割 |
| --- | --- |
| `ccbar tap` | stdin の JSON から `rate_limits` を取り出し、`~/Library/Caches/ccbar/state.json` に保存。status line の文字（例: `7d 41%`）を出力 |
| `ccbar show` | 保存した値と現在時刻からメニューバーの表示を作り、回復を通知（`notified.json` に記録）。`CCBar.app` が 30 秒ごとに呼ぶ |

回復の通知は、消費率が 50% 以上だった・回復から 10 分以内・同じ回復でまだ通知していない、のすべてを満たすときだけ出します。

## 必要なもの

- macOS 13 以降
- Rust（`ccbar` のビルド用）と Xcode Command Line Tools（`CCBar.app` のビルド用）
- status line に利用枠の値が届く Claude Code の契約（Pro / Max）

## インストール

```sh
git clone https://github.com/hina-kura49/ccbar && cd ccbar
cargo install --path .        # status line から呼ぶ ccbar
./app/build.sh --install      # /Applications/CCBar.app を作って起動
```

`CCBar.app` は初回の起動でログイン項目に登録されます。外したいときはメニューの「Launch at Login」を切ります。

## 設定

`~/.claude/settings.json` に追加します。

```json
{ "statusLine": { "type": "command", "command": "ccbar tap" } }
```

status line にも `7d 41%` と出ます。メニューバーは、次に Claude Code が status line を更新したときに追いつきます。

### 使い方

メニューバーの表示を押すと、次が出ます。

- 消費率・回復する時刻・回復までの残り時間
- **Updated**: Claude Code から最後に値が届いた時刻
- **Refresh Now**（⌘R）・**Launch at Login**・**Quit CCBar**（⌘Q）

`CCBAR_DIR` を設定すると、`~/Library/Caches/ccbar` 以外にファイルを置けます。

## アンインストール

```sh
pkill -x CCBar; rm -rf /Applications/CCBar.app
cargo uninstall ccbar
rm -rf ~/Library/Caches/ccbar
```

そのあと `~/.claude/settings.json` から `statusLine` の設定を消します。「システム設定 → 一般 → ログイン項目」に CCBar が残っていたら、そこでも外します。

## プライバシー

- API は呼びません。OAuth トークンやキーチェーンも読みません。
- 入力は、Claude Code が `ccbar tap` に渡す JSON だけです。保存するのは `rate_limits` だけで、Mac の中に置きます。
- ネットワークには何も送りません。通知は macOS に入っている `osascript` で出します。

## よくある質問と制限

- **メニューバーが `7d --` のまま。** 値が出るのは利用枠の値が届く契約のときだけで、Claude Code が一度 status line を更新してからです。回復した枠は JSON から落ちることがあります。
- **値が古い。** Claude Code を閉じている間は値が更新されません。メニューの「Updated」で確かめられます。
- **もう別の status line を使っている。** `ccbar tap` に置き換わります。今のものを残したいときは、自分のスクリプトから同じ JSON を `ccbar tap` の stdin に渡してください。
- **Linux / Windows は？** メニューバーのアプリが AppKit を使うので、macOS だけです。

## 開発

```sh
cargo test
cargo clippy --all-targets -- -D warnings
cargo deny check                       # ライセンスと脆弱性情報の検査
python3 scripts/third-party-notices.py # 依存を変えたら THIRD_PARTY_NOTICES.md を作り直す
```

## ライセンス

[MIT](LICENSE)。同梱しているクレートのライセンスは [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) にあります。どちらも `CCBar.app` の中にも入れています。

ccbar は非公式のコミュニティのツールです。Anthropic とは提携しておらず、Anthropic の承認も受けていません。Claude と Claude Code は Anthropic の商標です。
