# ccbar

[![CI](https://github.com/hina-kura49/ccbar/actions/workflows/ci.yml/badge.svg)](https://github.com/hina-kura49/ccbar/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

English | [日本語](README.ja.md)

A tiny macOS menu bar app that shows how much of your **Claude Code 7-day usage limit** you have used, and notifies you when it resets.

![ccbar in the menu bar](docs/demo.gif)

- Uses only the JSON that Claude Code passes to its status line. No API calls, no reading of OAuth tokens.
- `CCBar.app` (a small Swift app) draws the menu bar item; `ccbar` (Rust) does the work.
- The 5-hour window is not shown, because the status line often does not include it.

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

The status line itself also shows `7d 41%`.

## How it works

| Command | What it does |
| --- | --- |
| `ccbar tap` | Reads the status line JSON from stdin, extracts `rate_limits`, and saves it to `~/Library/Caches/ccbar/state.json` |
| `ccbar show` | Builds the menu bar text from the saved values and the current time, and sends the reset notification (recorded in `notified.json`). `CCBar.app` runs it every 30 seconds |

A reset notification is sent only when usage was 50% or more, the reset happened within the last 10 minutes, and that reset has not been notified yet.

Set `CCBAR_DIR` to store the files somewhere else.

## Notes

- Values only appear on plans that report rate limits. A window that has reset may drop out of the JSON.
- Values are not updated while Claude Code is closed. Check **Updated** in the menu.
- This is an unofficial community tool.

## Development

```sh
cargo test
cargo clippy --all-targets -- -D warnings
cargo deny check                       # license and advisory checks
python3 scripts/third-party-notices.py # regenerate THIRD_PARTY_NOTICES.md after changing dependencies
```

## License

[MIT](LICENSE). Licenses of bundled third-party crates are listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
