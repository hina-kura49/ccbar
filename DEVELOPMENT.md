# Developing ccbar

[![CI](https://github.com/hina-kura49/ccbar/actions/workflows/ci.yml/badge.svg)](https://github.com/hina-kura49/ccbar/actions/workflows/ci.yml)

ccbar has two parts: `ccbar`, a Rust command-line tool, and `CCBar.app`, a ~100-line Swift menu bar app (`app/main.swift`) that bundles `ccbar` as `Contents/MacOS/ccbar-cli`.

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

A reset notification is sent only when usage was 50% or more, the reset happened within the last 10 minutes, and that reset has not been notified yet. Notifications use the built-in `osascript`.

Set `CCBAR_DIR` to store the files somewhere other than `~/Library/Caches/ccbar`.

## Building

Requires Rust and the Xcode Command Line Tools.

```sh
cargo install --path .         # install the `ccbar` command to ~/.cargo/bin
./app/build.sh                 # build target/CCBar.app for this Mac
./app/build.sh --universal     # build a universal (Apple Silicon + Intel) app, as the release does
./app/build.sh --install       # build, copy to /Applications/CCBar.app and launch it
```

The app is ad-hoc signed (`codesign -s -`) and not notarized.

## Checks

```sh
cargo fmt --check
cargo test
cargo clippy --all-targets -- -D warnings
cargo deny check                       # license and advisory checks
python3 scripts/third-party-notices.py # regenerate THIRD_PARTY_NOTICES.md after changing dependencies
```

## Releasing

1. Bump `version` in `Cargo.toml` and `CFBundleShortVersionString` / `CFBundleVersion` in `app/Info.plist`, then run `cargo update -p ccbar`.
2. Commit, then push an annotated tag: `git tag -a v1.2.3 -m "Release notes"` and `git push origin v1.2.3`.
3. `.github/workflows/release.yml` builds the universal app and CLI and publishes `CCBar-macos-universal.zip`, `ccbar-macos-universal.tar.gz` and `SHA256SUMS` to a GitHub Release, using the tag message as the notes.

## Website

The product page lives in `site/` and is deployed to GitHub Pages by `.github/workflows/pages.yml` on every push to `main` that touches it.
