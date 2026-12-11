# Developing ccbar

[![CI](https://github.com/hina-kura49/ccbar/actions/workflows/ci.yml/badge.svg)](https://github.com/hina-kura49/ccbar/actions/workflows/ci.yml)

ccbar has two parts: `ccbar`, a Rust command-line tool, and `CCBar.app`, a small Swift menu bar app (`app/main.swift`, the guide's look in `app/GuideViews.swift`, language and first-launch logic in `app/Localization.swift`) that bundles `ccbar` as `Contents/MacOS/ccbar-cli`. The app's own text is in English and Japanese (`tr("…", "…")`, chosen by the Mac's first preferred language).

## How it works

```
Claude Code ──(status line JSON on stdin)──▶ ccbar tap ──▶ ~/Library/Caches/ccbar/state.json
                                                                      │
          menu bar ◀── CCBar.app ◀── ccbar show (every 30 s) ◀────────┘
                                          └──▶ reset notification
```

| Command | What it does |
| --- | --- |
| `ccbar tap` | Reads the status line JSON from stdin, extracts `rate_limits`, and saves it to `~/Library/Caches/ccbar/state.json`. Prints the status line text (for example `7d 41%`). With `--keep`, it then runs the status line that was there before (`statusline-previous.json`) with the same input and prints its output instead |
| `ccbar show` | Builds the menu bar text from the saved values and the current time, and sends the reset notification (recorded in `notified.json`). `CCBar.app` runs it every 30 seconds |
| `ccbar live on\|off\|status` | Turns live mode on or off (saved in `config.json`) and prints its state as JSON. Turning it on checks right away |
| `ccbar fetch` | Asks the usage endpoint once and prints the 7-day window as JSON (never the token) |
| `ccbar doctor` | Prints what the setup guide needs as JSON: whether Claude Code is installed and signed in (`~/.claude.json` has `oauthAccount`; no tokens are read), whether Claude Code's sign-in is in the keychain for live mode (`login_key`: `security find-generic-password` without `-w`, so only the item's existence is checked and the secret is never decrypted or read), whether the status line points to ccbar, when it last sent input, and the live mode state |
| `ccbar connect [--keep]` | Adds ccbar's `statusLine` to `~/.claude/settings.json` (following a symlink), after copying the file to `settings.json.ccbar-backup`. Keeps every other key in order; refuses invalid JSON (`invalid`) and another status line (`other`) unless `--keep`, which saves the old one to `statusline-previous.json` and runs it after ccbar |
| `ccbar disconnect` | Removes ccbar's `statusLine`, putting back the previous one if there was one |

In live mode, `ccbar show` also asks `https://api.anthropic.com/api/oauth/usage` at most every 5 minutes (`LIVE_INTERVAL_SECS`), using the access token Claude Code keeps in the keychain item `Claude Code-credentials`. The token goes to curl on stdin, never on the command line, and is never refreshed by ccbar (refreshing would rotate it and could sign Claude Code out). The outcome is saved in `live.json`.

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

Local builds are ad-hoc signed (`codesign -s -`) with the hardened runtime and not notarized.

## Signing and notarization

Releases are ad-hoc signed until the repository has these Actions secrets; with them, the release workflow
signs with a Developer ID, notarizes and staples. Without them every signing step is skipped.

| Secret | What it is |
| --- | --- |
| `MACOS_CERT_P12_BASE64` | *Developer ID Application* certificate + private key (.p12), base64-encoded |
| `MACOS_CERT_PASSWORD` | Password of the .p12 |
| `KEYCHAIN_PASSWORD` | Any random string for the temporary keychain on the runner |
| `NOTARY_KEY_ID` / `NOTARY_ISSUER_ID` | App Store Connect API key ID and issuer ID |
| `NOTARY_KEY_P8_BASE64` | `AuthKey_<id>.p8`, base64-encoded |

- `scripts/signing/import-cert.sh` imports the certificate and exports `SIGN_IDENTITY`.
- `app/build.sh` signs inside-out with `codesign --options runtime --timestamp`: `ccbar-cli` and the
  standalone `ccbar` (identifier `com.github.hina-kura49.ccbar.cli`), then `CCBar.app`. No entitlements are
  needed (the app only starts its own CLI and registers itself as a login item).
- `scripts/signing/notarize.sh` submits one zip with the app and the CLI (`xcrun notarytool submit --wait`),
  then the workflow staples CCBar.app and requires `spctl -a -vv` to report `source=Notarized Developer ID`.
- `scripts/make-dmg.sh` puts the stapled app in `CCBar-macos-universal.dmg`, signs the DMG, notarizes it with
  the same script and staples it (`spctl -a -t open --context context:primary-signature` must say Notarized).

Locally: `SIGN_IDENTITY="Developer ID Application: …" ./app/build.sh --universal`.
Check a release with `spctl -a -vv -t exec /Applications/CCBar.app` and `xcrun stapler validate /Applications/CCBar.app`.

## Checks

```sh
cargo fmt --check
cargo test
cargo clippy --all-targets -- -D warnings
./app/test.sh                          # the Swift app's language and first-launch tests
cargo deny check                       # license and advisory checks
python3 scripts/third-party-notices.py # regenerate THIRD_PARTY_NOTICES.md after changing dependencies
```

## Releasing

1. Bump `version` in `Cargo.toml` and `CFBundleShortVersionString` / `CFBundleVersion` in `app/Info.plist`, then run `cargo update -p ccbar`.
2. Commit, then push an annotated tag: `git tag -a v1.2.3 -m "Release notes"` and `git push origin v1.2.3`.
3. `.github/workflows/release.yml` builds the universal app and CLI and publishes `CCBar-macos-universal.dmg`, `CCBar-macos-universal.zip`, `ccbar-macos-universal.tar.gz` and `SHA256SUMS` to a GitHub Release, using the tag message as the notes.

## The DMG

`scripts/make-dmg.sh target/CCBar.app dist/CCBar.dmg` builds the drag-to-Applications disk image locally (not
signed unless `SIGN_IDENTITY` is set; Python 3.11+ needed). It uses [dmgbuild](https://github.com/dmgbuild/dmgbuild),
pinned with hashes in `packaging/dmg/requirements.txt`, which writes the window layout directly instead of
scripting Finder, so it also works on a headless CI runner. The layout is in `packaging/dmg/settings.py`; the
background is `packaging/dmg/background.svg`, rendered to `background.png` and `background@2x.png` by
`packaging/dmg/render-background.sh` (needs Google Chrome). Keep the window size in `settings.py` and the
image size the same.

## Website

The product page lives in `site/` and is deployed to GitHub Pages by `.github/workflows/pages.yml` on every push to `main` that touches it.
