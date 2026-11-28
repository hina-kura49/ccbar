# ccbar

[![CI](https://github.com/hina-kura49/ccbar/actions/workflows/ci.yml/badge.svg)](https://github.com/hina-kura49/ccbar/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

English | [日本語](README.ja.md)

A tiny macOS menu bar app that shows how much of your **Claude Code 7-day usage limit** you have used, and notifies you when it resets.

![ccbar: usage climbs in the menu bar, the menu opens, and a notification arrives when the limit resets](docs/demo.gif)

## Features

- **Always visible**: `7d 59%` sits in the menu bar, so you don't have to run `/usage` to check.
- **Reset notification**: a macOS notification tells you when your 7-day limit has reset.
- **No API calls, no tokens**: it only reads the JSON that Claude Code already passes to its status line.
- **Small and quiet**: a Rust command-line tool plus a ~100-line Swift app. It launches at login, and you can turn that off.

The 5-hour window is not shown, because the status line often does not include it.

## How it works

```
Claude Code ──(status line JSON on stdin)──▶ ccbar tap ──▶ ~/Library/Caches/ccbar/state.json
                                                                      │
          menu bar ◀── CCBar.app ◀── ccbar show (every 30 s) ◀────────┘
                                          └──▶ reset notification
```

| Command | What it does |
| --- | --- |
| `ccbar tap` | Reads the status line JSON from stdin, extracts `rate_limits`, and saves it to `~/Library/Caches/ccbar/state.json`. Prints the status line text (for example `7d 41%`) |
| `ccbar show` | Builds the menu bar text from the saved values and the current time, and sends the reset notification (recorded in `notified.json`). `CCBar.app` runs it every 30 seconds |

A reset notification is sent only when usage was 50% or more, the reset happened within the last 10 minutes, and that reset has not been notified yet.

## Requirements

- macOS 13 or later
- Rust (to build `ccbar`) and the Xcode Command Line Tools (to build `CCBar.app`)
- A Claude Code subscription that reports rate limits in the status line (Pro / Max)

## Install

```sh
git clone https://github.com/hina-kura49/ccbar && cd ccbar
cargo install --path .        # the `ccbar` command called from the status line
./app/build.sh --install      # builds /Applications/CCBar.app and launches it
```

`CCBar.app` adds itself to your login items on first launch. To turn that off, uncheck **Launch at Login** in its menu.

## Setup

Add this to `~/.claude/settings.json`:

```json
{ "statusLine": { "type": "command", "command": "ccbar tap" } }
```

The status line itself also shows `7d 41%`. The menu bar catches up the next time Claude Code refreshes its status line.

### Usage

Click the menu bar item to see:

- the usage, the reset time, and how long until it resets
- **Updated**: when Claude Code last sent values
- **Refresh Now** (⌘R), **Launch at Login**, **Quit CCBar** (⌘Q)

Set `CCBAR_DIR` to store the files somewhere other than `~/Library/Caches/ccbar`.

## Uninstall

```sh
pkill -x CCBar; rm -rf /Applications/CCBar.app
cargo uninstall ccbar
rm -rf ~/Library/Caches/ccbar
```

Then remove the `statusLine` entry from `~/.claude/settings.json`. If CCBar still appears in **System Settings → General → Login Items**, remove it there.

## Privacy

- ccbar never calls an API and never reads OAuth tokens or the keychain.
- The only input is the JSON that Claude Code pipes to `ccbar tap`. Only `rate_limits` is saved, on your Mac.
- Nothing is sent over the network. Notifications use the built-in `osascript`.

## FAQ and limitations

- **The menu bar shows `7d --`.** Values only appear on plans that report rate limits, and only after Claude Code has refreshed its status line at least once. A window that has reset may drop out of the JSON.
- **The value looks old.** Values are not updated while Claude Code is closed. Check **Updated** in the menu.
- **I already use a status line.** `ccbar tap` replaces it. To keep yours, have your own script pass the same JSON to `ccbar tap` on stdin.
- **Linux / Windows?** Only macOS is supported, because the menu bar app uses AppKit.

## Development

```sh
cargo test
cargo clippy --all-targets -- -D warnings
cargo deny check                       # license and advisory checks
python3 scripts/third-party-notices.py # regenerate THIRD_PARTY_NOTICES.md after changing dependencies
```

## License

[MIT](LICENSE). Licenses of bundled third-party crates are listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). Both files are also copied into `CCBar.app`.

ccbar is an unofficial community tool. It is not affiliated with or endorsed by Anthropic. Claude and Claude Code are trademarks of Anthropic.
