# ccbar

[English](README.md) | 日本語

![メニューバーの ccbar](docs/demo.gif)

Claude Code の **7日枠の消費率** を macOS のメニューバーに常時表示し、枠が回復したら通知する小さなツールです。

```
7d 14%
```

- Claude Code の status line が渡す JSON だけを使います（API 直叩き・OAuth トークンの読み取りはしません）。
- メニューバーの表示は `CCBar.app`（Swift の小さなアプリ）が受け持ち、計算は Rust の `ccbar` が行います。
- 5時間枠は値が届かないことが多いので表示しません。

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

## 仕組み

| コマンド | 役割 |
| --- | --- |
| `ccbar tap` | stdin の JSON から `rate_limits` を取り出し `~/Library/Caches/ccbar/state.json` に保存 |
| `ccbar show` | 保存した値と現在時刻から表示を作り、回復を通知（`notified.json` に記録）。`CCBar.app` が 30 秒ごとに呼ぶ |

回復の通知は、消費率 50% 以上・回復から 10 分以内・同じ回復で未通知のときだけ出します。

## 注意

- 値が出るのは Pro / Max 契約のときだけです。回復した枠は JSON から落ちることがあります。
- Claude Code を閉じている間は値が更新されません（メニューの「Updated」で確認できます）。

## ライセンス

[MIT](LICENSE)。同梱しているクレートのライセンスは [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) にあります。
