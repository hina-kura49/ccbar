//! Side effects (file I/O and osascript). Keep this thin.

use serde::{Deserialize, Serialize};
use std::fs::{self, DirBuilder, OpenOptions};
use std::io::{self, Read, Write};
use std::os::unix::fs::{DirBuilderExt, OpenOptionsExt, PermissionsExt};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

/// Upper bound on bytes read, so an oversized input or file cannot use much memory.
const MAX_BYTES: u64 = 256 * 1024;

pub fn now_secs() -> u64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

fn data_dir() -> PathBuf {
    if let Some(d) = std::env::var_os("CCBAR_DIR") {
        return PathBuf::from(d);
    }
    let home = std::env::var_os("HOME")
        .map(PathBuf::from)
        .unwrap_or_default();
    home.join("Library/Caches/ccbar")
}

/// Create the data directory (0700, owner only). Refuse to use it if it is a symlink.
fn ensure_dir(dir: &Path) -> io::Result<()> {
    if let Ok(meta) = fs::symlink_metadata(dir) {
        if meta.file_type().is_symlink() {
            return Err(io::Error::other("data directory is a symlink"));
        }
        return Ok(());
    }
    DirBuilder::new().recursive(true).mode(0o700).create(dir)
}

/// Read stdin up to the size limit.
pub fn read_stdin_limited() -> io::Result<String> {
    let mut buf = String::new();
    io::stdin().take(MAX_BYTES).read_to_string(&mut buf)?;
    Ok(buf)
}

/// Read a JSON file. Missing, broken or oversized files yield the default value.
pub fn read_json<T: for<'de> Deserialize<'de> + Default>(name: &str) -> T {
    let Ok(f) = fs::File::open(data_dir().join(name)) else {
        return T::default();
    };
    let mut buf = Vec::new();
    if f.take(MAX_BYTES).read_to_end(&mut buf).is_err() {
        return T::default();
    }
    serde_json::from_slice(&buf).unwrap_or_default()
}

/// Write to a fresh temp file (0600, fails if it exists) and rename it into place.
pub fn write_json_atomic<T: Serialize>(name: &str, value: &T) -> io::Result<()> {
    let dir = data_dir();
    ensure_dir(&dir)?;
    let tmp = dir.join(format!("{name}.{}.tmp", std::process::id()));
    let result = (|| {
        let mut f = OpenOptions::new()
            .write(true)
            .create_new(true)
            .mode(0o600)
            .open(&tmp)?;
        f.write_all(&serde_json::to_vec(value)?)?;
        fs::rename(&tmp, dir.join(name))
    })();
    if result.is_err() {
        let _ = fs::remove_file(&tmp);
    }
    result
}

/// Show a notification. Pass only fixed strings: they are embedded in AppleScript.
pub fn notify(title: &str, message: &str) {
    let esc = |s: &str| s.replace('\\', "\\\\").replace('"', "\\\"");
    let script = format!(
        "display notification \"{}\" with title \"{}\"",
        esc(message),
        esc(title)
    );
    let _ = Command::new("/usr/bin/osascript")
        .args(["-e", &script])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status();
}

fn home() -> Option<PathBuf> {
    std::env::var_os("HOME").map(PathBuf::from)
}

/// Read a file up to `limit` bytes. `Ok(None)` if it does not exist; an error if it is larger.
fn read_text_limited(path: &Path, limit: u64) -> io::Result<Option<String>> {
    let f = match fs::File::open(path) {
        Ok(f) => f,
        Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(None),
        Err(e) => return Err(e),
    };
    let mut buf = String::new();
    f.take(limit + 1).read_to_string(&mut buf)?;
    if buf.len() as u64 > limit {
        return Err(io::Error::other("file too large"));
    }
    Ok(Some(buf))
}

/// Claude Code's user settings file. If it is a symlink (dotfiles), the file it points to.
pub fn claude_settings_path() -> Option<PathBuf> {
    let path = home()?.join(".claude/settings.json");
    Some(fs::canonicalize(&path).unwrap_or(path))
}

/// The text of Claude Code's user settings, or `None` if the file does not exist yet.
pub fn read_claude_settings() -> io::Result<Option<String>> {
    let path = claude_settings_path().ok_or_else(|| io::Error::other("HOME is not set"))?;
    read_text_limited(&path, 4 * MAX_BYTES)
}

/// Replace Claude Code's user settings with `text`. The current file, if any, is first copied
/// to `settings.json.ccbar-backup` next to it. The new file is written to a temp file and
/// renamed into place, keeping the old file's permissions.
pub fn write_claude_settings(text: &str) -> io::Result<()> {
    let path = claude_settings_path().ok_or_else(|| io::Error::other("HOME is not set"))?;
    let dir = path
        .parent()
        .ok_or_else(|| io::Error::other("no parent directory"))?;
    fs::create_dir_all(dir)?;
    let mode = match fs::metadata(&path) {
        Ok(meta) => {
            fs::copy(&path, path.with_extension("json.ccbar-backup"))?;
            meta.permissions().mode() & 0o777
        }
        Err(_) => 0o644,
    };
    let tmp = dir.join(format!(".settings.json.ccbar.{}.tmp", std::process::id()));
    let result = (|| {
        let mut f = OpenOptions::new()
            .write(true)
            .create_new(true)
            .mode(mode)
            .open(&tmp)?;
        f.write_all(text.as_bytes())?;
        f.sync_all()?;
        fs::rename(&tmp, &path)
    })();
    if result.is_err() {
        let _ = fs::remove_file(&tmp);
    }
    result
}

/// The `statusLine.command` from Claude Code's user settings, if any.
pub fn claude_statusline_command() -> Option<String> {
    let text = read_claude_settings().ok()??;
    let v: serde_json::Value = serde_json::from_str(&text).ok()?;
    v.get("statusLine")?
        .get("command")?
        .as_str()
        .map(str::to_string)
}

/// Where Claude Code's installers put the `claude` command.
const CLAUDE_COMMANDS: &[&str] = &[
    ".local/bin/claude",
    ".claude/local/claude",
    ".npm-global/bin/claude",
    ".volta/bin/claude",
    ".bun/bin/claude",
    "/opt/homebrew/bin/claude",
    "/usr/local/bin/claude",
];

/// Whether Claude Code looks installed on this Mac, and whether someone has signed in to it.
/// Only checks that the files exist and that `~/.claude.json` has an `oauthAccount` entry;
/// no tokens are read.
pub fn claude_install_state() -> (bool, bool) {
    let Some(home) = home() else {
        return (false, false);
    };
    let config = home.join(".claude.json");
    let installed = config.exists() || CLAUDE_COMMANDS.iter().any(|c| home.join(c).exists());
    let signed_in = read_text_limited(&config, 64 * MAX_BYTES)
        .ok()
        .flatten()
        .and_then(|t| serde_json::from_str::<serde_json::Value>(&t).ok())
        .is_some_and(|v| v.get("oauthAccount").is_some_and(|a| a.is_object()));
    (installed, signed_in)
}

/// Run a status line command with the given input and return what it printed.
pub fn run_status_command(command: &str, input: &str) -> Option<String> {
    let mut child = Command::new("/bin/sh")
        .args(["-c", command])
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .ok()?;
    if let Some(mut stdin) = child.stdin.take() {
        let _ = stdin.write_all(input.as_bytes());
    }
    let out = child.wait_with_output().ok()?;
    String::from_utf8(out.stdout).ok()
}
