<p align="center"><img src="site/icon.png" width="96" height="96" alt="ccbar icon"></p>

<h1 align="center">ccbar</h1>

<p align="center"><b>Your Claude Code limit, always in sight.</b><br>
A tiny macOS menu bar app that shows how much of your Claude Code 7-day usage you have used, and tells you the moment it resets.</p>

<p align="center">
  <a href="https://github.com/hina-kura49/ccbar/releases/latest/download/CCBar-macos-universal.dmg"><b>Download for macOS</b></a> ·
  <a href="https://hina-kura49.github.io/ccbar/">Website</a> ·
  English | <a href="README.ja.md">日本語</a>
</p>

<p align="center">Free &amp; open source · macOS 13+ · Apple Silicon &amp; Intel</p>

<p align="center"><b>New here? Read the <a href="https://hina-kura49.github.io/ccbar/guide.html">step-by-step guide</a></b> (no coding needed) · <a href="https://hina-kura49.github.io/ccbar/guide.ja.html">使い方（日本語）</a></p>

![ccbar: usage climbs in the menu bar, the menu opens, and a notification arrives when the limit resets](docs/demo.gif)

## When you'll use it

- **Thursday evening, deciding whether to start a big refactor.** The menu bar says `7d 86%` and the limit resets Saturday morning, so you save the refactor for Saturday instead of getting cut off halfway.
- **Pacing a multi-day task.** A glance each morning tells you whether you are on pace, so you spread the heavy sessions across the week.
- **The moment your limit resets.** A notification tells you right away, so you don't keep running `/usage` to check.
- **Before a deadline.** Seeing your usage all the time helps you keep enough in reserve for the final fixes.

## Features

- **Always visible**: `7d 59%` sits in the menu bar. Click it for the reset time and how long until it resets.
- **Reset notification**: a macOS notification tells you when your 7-day limit has reset.
- **Private by default**: out of the box it only reads the data Claude Code already passes to its status line. No API calls, no tokens.
- **Live usage (optional)**: turn it on to count cloud and Remote Control sessions too. It isn't an officially published mechanism, so it may stop working without notice.
- **Small and quiet**: launches at login (you can turn that off) and stays out of your way.

## Download

**[Download CCBar-macos-universal.dmg](https://github.com/hina-kura49/ccbar/releases/latest/download/CCBar-macos-universal.dmg)** (latest release, Apple Silicon and Intel). All versions are on the [Releases](https://github.com/hina-kura49/ccbar/releases) page, with `SHA256SUMS` to verify the download. The same app also comes as `CCBar-macos-universal.zip`, with the standalone `ccbar` command inside.

You need macOS 13 or later and a Claude Code plan that reports usage limits in the status line (Pro or Max).

**Who it's for:** people who use Claude Code in the Terminal on this Mac. If you use Claude Code only in the browser (cloud) or on other devices, ccbar doesn't support that yet, because the only official way to receive the numbers is the status line of Claude Code running in the Terminal.

## Install

1. **Open the DMG and drag.** Double-click the downloaded DMG. In the window that opens, drag **CCBar** onto the **Applications** folder next to it, then eject the DMG. (From the zip instead: unzip it and move **CCBar.app** to **Applications**.)
2. **Open it.** Open CCBar from your **Applications** folder. The first time, macOS asks you to confirm opening an app downloaded from the internet; click **Open**. `7d --` appears in your menu bar.
3. **Connect Claude Code.** Add this to `~/.claude/settings.json` (create the file if it doesn't exist):

   ```json
   {
     "statusLine": {
       "type": "command",
       "command": "/Applications/CCBar.app/Contents/MacOS/ccbar-cli tap"
     }
   }
   ```

   The next time Claude Code refreshes its status line, your usage appears in the menu bar, for example `7d 41%`.

CCBar adds itself to your login items on first launch. To turn that off, uncheck **Launch at Login** in its menu.

## Using it

Click the menu bar item to see:

- the usage, the reset time, and how long until it resets
- **Updated**: how long ago Claude Code last sent values
- **Refresh Now** (⌘R), **Live Usage (All Sessions)**, **Launch at Login**, **Setup Guide…**, **Quit CCBar** (⌘Q)

On first launch, CCBar opens a short **setup guide** (in English or Japanese, following your Mac's language). It checks that Claude Code is installed and signed in, connects it with one button (**Connect Automatically**, which backs up `settings.json` first and can be undone), and shows how to read the menu bar. Reopen it any time with **Setup Guide…**. The [step-by-step guide](https://hina-kura49.github.io/ccbar/guide.html) on the website shows the same steps with pictures.

Prefer to let Claude Code do it? Give it [SETUP-WITH-CLAUDE.md](SETUP-WITH-CLAUDE.md) and say "Do this."

### Live usage (optional)

Cloud sessions and sessions started by `claude remote-control` don't run the status line. With **Live Usage** on, CCBar asks Claude for your account's usage every 5 minutes, so those sessions count right away.

- It reuses the sign-in Claude Code saved in your keychain (`Claude Code-credentials`). It never refreshes or changes it; if it has expired, CCBar waits until Claude Code refreshes it.
- The first time, macOS may ask whether `security` can use that keychain item. Click **Allow** or **Always Allow**.
- It isn't an officially published mechanism, so it may stop working without notice. It uses an endpoint Claude Code itself uses but that isn't publicly documented. If it stops working, CCBar falls back to the status line.

## Privacy

- By default, ccbar never calls an API and never reads OAuth tokens or the keychain. The only input is the data Claude Code passes to its status line, and nothing is sent over the network.
- Only when you turn on **Live Usage**, ccbar reads Claude Code's access token from your keychain and sends it to Anthropic (`api.anthropic.com`) to ask for your usage. The token is passed to curl on stdin, never saved by ccbar, and never sent anywhere else.
- Only the rate limit values are saved, on your Mac.
- The setup guide checks whether Claude Code is signed in by looking only at whether `~/.claude.json` has an account entry. It never reads tokens.
- **Connect Automatically** (`ccbar-cli connect`) copies `~/.claude/settings.json` to `settings.json.ccbar-backup` before adding the `statusLine` entry, and leaves the file alone if it isn't valid JSON. **Undo** (`ccbar-cli disconnect`) takes it out again.

## FAQ

- **Is the app signed?** Yes. CCBar.app is signed with a Developer ID and notarized by Apple, so macOS opens it without the "can't verify" warning. The full source is here if you'd rather build it yourself.
- **The menu bar shows `7d --`.** First check that you are signed in to Claude Code: open **Setup Guide…** and look for the green check on the sign-in page. Then check that it says **Connected** on the next page, and send a message in Claude Code. Values appear only on plans that report usage limits, and only after Claude Code has refreshed its status line at least once. A window that has just reset may drop out for a while.
- **The value looks old.** Values are updated only while Claude Code is running in a terminal on this Mac. Check **Updated** in the menu. After 3 hours without an update, the bar shows `7d ≥41%`: usage may be higher, because the limit is shared across sessions.
- **Cloud sessions and Remote Control.** Claude Code on the web and sessions started by `claude remote-control` don't run the status line, so they can't send values. Their usage still counts toward the same limit, and shows up the next time a terminal session on your Mac refreshes. Turn on **Live Usage** to count them right away. Using Claude Code only in the cloud, with no terminal session on this Mac, isn't supported yet.
- **I already use a status line.** The setting above replaces it. To keep yours, have your own script pass the same JSON to `ccbar-cli tap` on stdin.
- **Why not the 5-hour window?** The status line often doesn't include it.
- **Linux / Windows?** Only macOS is supported, because the menu bar app uses AppKit.

## Uninstall

Choose **Quit CCBar** from its menu, then delete `/Applications/CCBar.app` and `~/Library/Caches/ccbar`, and remove the `statusLine` entry from `~/.claude/settings.json`. If CCBar still appears in **System Settings → General → Login Items**, remove it there.

## Build from source

For developers: install Rust and the Xcode Command Line Tools, then

```sh
git clone https://github.com/hina-kura49/ccbar && cd ccbar
cargo install --path .        # the `ccbar` command
./app/build.sh --install      # builds /Applications/CCBar.app and launches it
```

and use `"command": "ccbar tap"` in the setting above. How it works, the commands, and the development workflow are in [DEVELOPMENT.md](DEVELOPMENT.md).

## License

[MIT](LICENSE). Licenses of bundled third-party crates are listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). Both files are also copied into `CCBar.app`.

ccbar is an unofficial community tool. It is not affiliated with or endorsed by Anthropic. Claude and Claude Code are trademarks of Anthropic.
