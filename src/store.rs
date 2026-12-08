//! Side effects (file I/O and osascript). Keep this thin.

use serde::{Deserialize, Serialize};
use std::fs::{self, DirBuilder, OpenOptions};
use std::io::{self, Read, Write};
use std::os::unix::fs::{DirBuilderExt, OpenOptionsExt};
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

/// The `statusLine.command` from Claude Code's user settings, if any.
pub fn claude_statusline_command() -> Option<String> {
    let home = std::env::var_os("HOME").map(PathBuf::from)?;
    let f = fs::File::open(home.join(".claude/settings.json")).ok()?;
    let mut buf = Vec::new();
    f.take(MAX_BYTES).read_to_end(&mut buf).ok()?;
    let v: serde_json::Value = serde_json::from_slice(&buf).ok()?;
    v.get("statusLine")?
        .get("command")?
        .as_str()
        .map(str::to_string)
}
