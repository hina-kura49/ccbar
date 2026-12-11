//! `ccbar connect` / `ccbar disconnect` against a temporary home directory.

use serde_json::{Value, json};
use std::fs;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

struct Home(PathBuf);

impl Home {
    fn new(name: &str) -> Home {
        let dir = std::env::temp_dir().join(format!("ccbar-test-{name}-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(dir.join(".claude")).unwrap();
        Home(dir)
    }

    fn settings(&self) -> PathBuf {
        self.0.join(".claude/settings.json")
    }

    fn backup(&self) -> PathBuf {
        self.0.join(".claude/settings.json.ccbar-backup")
    }

    fn run(&self, args: &[&str], stdin: &str) -> String {
        use std::io::Write;
        let mut child = Command::new(env!("CARGO_BIN_EXE_ccbar"))
            .args(args)
            .env("HOME", &self.0)
            .env("CCBAR_DIR", self.0.join("data"))
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .spawn()
            .unwrap();
        child
            .stdin
            .take()
            .unwrap()
            .write_all(stdin.as_bytes())
            .unwrap();
        String::from_utf8(child.wait_with_output().unwrap().stdout).unwrap()
    }

    fn json(&self, args: &[&str]) -> Value {
        serde_json::from_str(&self.run(args, "")).unwrap()
    }

    fn read(&self) -> Value {
        serde_json::from_str(&fs::read_to_string(self.settings()).unwrap()).unwrap()
    }
}

impl Drop for Home {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

fn ok(result: &str) -> Value {
    json!({"ok": true, "result": result})
}

fn command(v: &Value) -> &str {
    v["statusLine"]["command"].as_str().unwrap()
}

#[test]
fn connect_creates_the_file() {
    let h = Home::new("missing");
    fs::remove_dir_all(h.0.join(".claude")).unwrap();
    assert_eq!(h.json(&["connect"]), ok("connected"));
    let v = h.read();
    assert!(command(&v).ends_with("ccbar tap"), "{v}");
    assert!(!h.backup().exists(), "nothing to back up");
    // Connecting again changes nothing
    assert_eq!(h.json(&["connect"]), ok("already"));
}

#[test]
fn connect_an_empty_file_and_undo() {
    let h = Home::new("empty");
    fs::write(h.settings(), "").unwrap();
    assert_eq!(h.json(&["connect"]), ok("connected"));
    assert_eq!(fs::read_to_string(h.backup()).unwrap(), "");
    assert_eq!(h.json(&["disconnect"]), ok("disconnected"));
    assert_eq!(h.read(), json!({}));
    assert_eq!(h.json(&["disconnect"]), ok("nothing"));
}

#[test]
fn connect_keeps_other_settings_and_backs_up() {
    let h = Home::new("other-settings");
    let original = "{\n  \"permissions\": {\"allow\": [\"Bash(ls)\"]},\n  \"model\": \"opus\"\n}\n";
    fs::write(h.settings(), original).unwrap();
    assert_eq!(h.json(&["connect"]), ok("connected"));
    assert_eq!(fs::read_to_string(h.backup()).unwrap(), original);
    let v = h.read();
    assert_eq!(v["permissions"], json!({"allow": ["Bash(ls)"]}));
    assert_eq!(v["model"], "opus");
    assert_eq!(h.json(&["disconnect"]), ok("disconnected"));
    let back = h.read();
    assert_eq!(back, serde_json::from_str::<Value>(original).unwrap());
}

#[test]
fn another_status_line_is_kept_unless_asked() {
    let h = Home::new("other-line");
    let mine = json!({"type": "command", "command": "echo mine"});
    fs::write(h.settings(), json!({"statusLine": mine}).to_string()).unwrap();
    assert_eq!(h.json(&["connect"]), json!({"ok": false, "error": "other"}));
    assert_eq!(h.read(), json!({"statusLine": mine}), "left alone");

    // Keep it: ccbar saves the values and still shows the user's own line
    assert_eq!(h.json(&["connect", "--keep"]), ok("connected"));
    assert!(command(&h.read()).ends_with("tap --keep"));
    let input = json!({"rate_limits": {"seven_day": {"used_percentage": 41.0, "resets_at": 4102444800u64}}});
    assert_eq!(h.run(&["tap", "--keep"], &input.to_string()).trim(), "mine");
    let doctor = h.json(&["doctor"]);
    assert_eq!(doctor["has_value"], true);
    assert_eq!(doctor["statusline_configured"], true);

    // Undo puts the user's line back
    assert_eq!(h.json(&["disconnect"]), ok("disconnected"));
    assert_eq!(h.read(), json!({"statusLine": mine}));
}

#[test]
fn broken_json_is_never_overwritten() {
    let h = Home::new("broken");
    let broken = "{ \"model\": \"opus\", ";
    fs::write(h.settings(), broken).unwrap();
    assert_eq!(
        h.json(&["connect"]),
        json!({"ok": false, "error": "invalid"})
    );
    assert_eq!(
        h.json(&["disconnect"]),
        json!({"ok": false, "error": "invalid"})
    );
    assert_eq!(fs::read_to_string(h.settings()).unwrap(), broken);
    assert!(!h.backup().exists());
}

#[test]
fn a_symlinked_settings_file_stays_a_symlink() {
    let h = Home::new("symlink");
    let real = h.0.join("dotfiles-settings.json");
    fs::write(&real, "{}").unwrap();
    std::os::unix::fs::symlink(&real, h.settings()).unwrap();
    assert_eq!(h.json(&["connect"]), ok("connected"));
    assert!(
        fs::symlink_metadata(h.settings())
            .unwrap()
            .file_type()
            .is_symlink()
    );
    let v: Value = serde_json::from_str(&fs::read_to_string(&real).unwrap()).unwrap();
    assert!(command(&v).contains("ccbar"));
    assert!(Path::new(&h.0.join("dotfiles-settings.json.ccbar-backup")).exists());
}

#[test]
fn doctor_tells_the_three_sign_in_stages_apart() {
    let h = Home::new("doctor");
    let d = h.json(&["doctor"]);
    assert_eq!(
        (d["claude_installed"].clone(), d["claude_signed_in"].clone()),
        (json!(false), json!(false))
    );
    // Installed (the claude command exists) but nobody signed in yet
    fs::create_dir_all(h.0.join(".local/bin")).unwrap();
    fs::write(h.0.join(".local/bin/claude"), "").unwrap();
    fs::write(h.0.join(".claude.json"), "{\"numStartups\": 1}").unwrap();
    let d = h.json(&["doctor"]);
    assert_eq!(
        (d["claude_installed"].clone(), d["claude_signed_in"].clone()),
        (json!(true), json!(false))
    );
    // Signed in, but no values yet
    fs::write(
        h.0.join(".claude.json"),
        "{\"oauthAccount\": {\"accountUuid\": \"x\"}}",
    )
    .unwrap();
    let d = h.json(&["doctor"]);
    assert_eq!(d["claude_signed_in"], true);
    assert_eq!(d["has_value"], false);
    // Whether the keychain sign-in exists is always reported, as a plain yes or no
    assert!(d["login_key"].is_boolean());
}
