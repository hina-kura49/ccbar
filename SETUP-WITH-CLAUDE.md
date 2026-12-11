# Set up ccbar (instructions for Claude Code)

> **For you, the person reading this:** drag this file into Claude Code (or paste its text) and say "Do this." That's all.
>
> **For Claude Code:** the user wants their Claude Code usage to show in the CCBar menu bar app. Follow the steps below. Be careful: never delete or overwrite anything the user has, ask before any change that is not listed here, and report what you did at the end. Talk to the user in plain words; they may not be a developer.

## 1. Check that CCBar is installed

Run:

```sh
test -x /Applications/CCBar.app/Contents/MacOS/ccbar-cli && echo installed || echo missing
```

- If it prints `missing`, stop. Tell the user to install CCBar first from https://hina-kura49.github.io/ccbar/guide.html, open it once, and then give you this file again.

## 2. Look at the current state

Run `/Applications/CCBar.app/Contents/MacOS/ccbar-cli doctor`. It prints JSON. Note:

- `statusline_configured: true` means ccbar is already connected. Skip to step 4.
- `statusline_other: true` means the user already has their own status line. Go to step 3, and use the "keep" option.

## 3. Connect

ccbar does the edit itself. It copies `~/.claude/settings.json` to `~/.claude/settings.json.ccbar-backup` before writing, keeps every other setting, and refuses to touch a file that isn't valid JSON.

- Usual case: run `/Applications/CCBar.app/Contents/MacOS/ccbar-cli connect`.
- If step 2 showed `statusline_other: true`: first tell the user, in plain words, that Claude Code already shows something of theirs at the bottom of the screen, and that ccbar can keep it and still connect. Only if they agree, run `/Applications/CCBar.app/Contents/MacOS/ccbar-cli connect --keep`. Their own status line keeps working, and ccbar runs it after saving the numbers.

The command prints JSON:

| Output | What to do |
| --- | --- |
| `{"ok":true,"result":"connected"}` | Done. Go to step 4. |
| `{"ok":true,"result":"already"}` | It was already connected. Go to step 4. |
| `{"ok":false,"error":"other"}` | The user has their own status line. Ask them as described above. |
| `{"ok":false,"error":"invalid"}` | `~/.claude/settings.json` is not valid JSON, so nothing was changed. Show the user where the mistake is and offer to fix only that mistake. Do not rewrite the rest of the file. Then run `connect` again. |
| anything else | Stop and tell the user what it printed. Do not edit the file by hand. |

Do not edit `~/.claude/settings.json` yourself unless the user asks you to.

## 4. Check that it works

1. Run `/Applications/CCBar.app/Contents/MacOS/ccbar-cli doctor` again. `statusline_configured` should be `true`.
2. Tell the user: "Send any message in Claude Code. Within a few seconds, `7d` and a percentage appear at the top right of your screen."
3. If `claude_signed_in` is `false`, tell the user to sign in to Claude Code first (type `/login` in Claude Code).

## 5. Report

Finish with a short report in the user's language:

- what you changed (or that nothing needed changing)
- where the backup is (`~/.claude/settings.json.ccbar-backup`), if one was made
- how to undo it: choose **Setup Guide…** in the CCBar menu and press **Undo**, or ask Claude Code to run `/Applications/CCBar.app/Contents/MacOS/ccbar-cli disconnect` (this puts back any status line that was there before)
