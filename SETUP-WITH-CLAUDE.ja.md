# ccbar の設定（Claude Code への指示）

> **読んでいるあなたへ:** このファイルを Claude Code の画面にドラッグして（または中身を貼って）、「これをやって」と言うだけです。
>
> **Claude Code へ:** この人は、Claude Code の使用量をメニューバーのアプリ CCBar に出したいと思っています。次の手順で進めてください。この人のものは消さない・上書きしないこと。ここに書いていない変更は、する前に必ず聞くこと。最後に、何をしたかを報告すること。この人は開発者ではないかもしれないので、やさしい言葉で話してください。

## 1. CCBar が入っているか確かめる

次を実行します。

```sh
test -x /Applications/CCBar.app/Contents/MacOS/ccbar-cli && echo installed || echo missing
```

- `missing` と出たら、ここで止めます。「先に https://hina-kura49.github.io/ccbar/guide.ja.html から CCBar を入れて一度開き、もう一度このファイルを渡してください」と伝えます。

## 2. 今の状態を見る

`/Applications/CCBar.app/Contents/MacOS/ccbar-cli doctor` を実行します。JSON が出ます。

- `statusline_configured: true` なら、もうつながっています。手順 4 へ進みます。
- `statusline_other: true` なら、この人は自分の status line をすでに使っています。手順 3 の「残してつなぐ」を使います。

## 3. つなぐ

書きかえは ccbar 自身がします。書く前に `~/.claude/settings.json` を `~/.claude/settings.json.ccbar-backup` に控え、ほかの設定はそのまま残し、JSON として正しくないファイルには触りません。

- ふつうは `/Applications/CCBar.app/Contents/MacOS/ccbar-cli connect` を実行します。
- 手順 2 で `statusline_other: true` だったとき: まず「Claude Code の画面の下に、あなたの表示がすでにあります。それを残したまま CCBar もつなげます」とやさしく伝えます。いいと言われたときだけ、`/Applications/CCBar.app/Contents/MacOS/ccbar-cli connect --keep` を実行します。この人の表示はそのまま動き、ccbar は数字を控えたあとにそれを動かします。

出てくる JSON と、することは次のとおりです。

| 出力 | すること |
| --- | --- |
| `{"ok":true,"result":"connected"}` | 済みました。手順 4 へ。 |
| `{"ok":true,"result":"already"}` | もともとつながっていました。手順 4 へ。 |
| `{"ok":false,"error":"other"}` | この人の status line があります。上のとおりに聞きます。 |
| `{"ok":false,"error":"invalid"}` | `~/.claude/settings.json` が JSON として正しくないので、何も変えていません。どこが間違っているかを見せ、その間違いだけを直してよいか聞きます。ほかの所は書きかえません。直したら、もう一度 `connect` を実行します。 |
| それ以外 | 止めて、出た内容をそのまま伝えます。手でファイルを書きかえないでください。 |

この人に頼まれない限り、`~/.claude/settings.json` を自分で書きかえないでください。

## 4. つながったか確かめる

1. もう一度 `/Applications/CCBar.app/Contents/MacOS/ccbar-cli doctor` を実行します。`statusline_configured` が `true` なら成功です。
2. 「Claude Code で何か 1 つ送ってください。数秒で、画面の右上に `7d` と数字が出ます」と伝えます。
3. `claude_signed_in` が `false` なら、「先に Claude Code にログインしてください（Claude Code で `/login` と打ちます）」と伝えます。

## 5. 報告する

最後に、この人の言葉で短く報告します。

- 何を変えたか（変える必要がなかったなら、そのこと）
- 控えの場所（作ったときは `~/.claude/settings.json.ccbar-backup`）
- 元に戻し方: CCBar のメニューの「使い方ガイド…」で「元に戻す」を押すか、Claude Code に `/Applications/CCBar.app/Contents/MacOS/ccbar-cli disconnect` を実行してもらう（つなぐ前にあった表示も元に戻ります）
