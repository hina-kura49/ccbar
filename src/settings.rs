//! Connecting Claude Code to ccbar by editing `~/.claude/settings.json`, so nobody has to edit
//! JSON by hand. Pure functions: they take the file's text and return the new text. Reading,
//! backing up and writing the file is in [`crate::store`].

use serde_json::{Map, Value};

/// What to do with the settings file.
#[derive(Debug, PartialEq)]
pub enum Plan {
    /// Write this text. `previous` is a status line that was there before and that ccbar now
    /// runs after itself (saved so it can be put back).
    Write {
        text: String,
        previous: Option<Value>,
    },
    /// The file is already as wanted.
    Nothing,
}

#[derive(Debug, PartialEq)]
pub enum SettingsError {
    /// The file is not a JSON object, so it is left alone.
    Invalid,
    /// Another status line is set. It is not replaced unless asked to keep it.
    OtherStatusLine,
}

impl SettingsError {
    pub fn code(&self) -> &'static str {
        match self {
            SettingsError::Invalid => "invalid",
            SettingsError::OtherStatusLine => "other",
        }
    }
}

/// Whether a status line command already sends its input to ccbar.
pub fn is_ours(command: &str) -> bool {
    command.contains("ccbar")
}

/// Quote a path for the shell that runs the status line command, if it needs it.
pub fn shell_quote(s: &str) -> String {
    let plain = !s.is_empty()
        && s.chars()
            .all(|c| c.is_ascii_alphanumeric() || "/._-+".contains(c));
    if plain {
        s.to_string()
    } else {
        format!("'{}'", s.replace('\'', r"'\''"))
    }
}

fn parse(existing: Option<&str>) -> Result<Map<String, Value>, SettingsError> {
    match existing {
        None => Ok(Map::new()),
        Some(t) if t.trim().is_empty() => Ok(Map::new()),
        Some(t) => match serde_json::from_str::<Value>(t) {
            Ok(Value::Object(m)) => Ok(m),
            _ => Err(SettingsError::Invalid),
        },
    }
}

fn to_text(m: Map<String, Value>) -> String {
    let mut s = serde_json::to_string_pretty(&Value::Object(m)).unwrap_or_default();
    s.push('\n');
    s
}

fn status_command(m: &Map<String, Value>) -> Option<&str> {
    m.get("statusLine")?.get("command")?.as_str()
}

/// Add ccbar's status line. `cli` is the path of `ccbar-cli`. With `keep_other`, an existing
/// status line is kept: ccbar runs it after saving the values and shows its output.
pub fn plan_connect(
    existing: Option<&str>,
    cli: &str,
    keep_other: bool,
) -> Result<Plan, SettingsError> {
    let mut m = parse(existing)?;
    let tap = format!("{} tap", shell_quote(cli));
    let previous = match m.get("statusLine") {
        None => None,
        Some(_) if status_command(&m).is_some_and(is_ours) => return Ok(Plan::Nothing),
        Some(_) if !keep_other => return Err(SettingsError::OtherStatusLine),
        Some(old) => Some(old.clone()),
    };
    let line = match &previous {
        // Keep the other fields (such as padding) and run the old command after ccbar
        Some(Value::Object(old)) if old.get("command").is_some_and(Value::is_string) => {
            let mut line = old.clone();
            line.insert("command".into(), Value::String(format!("{tap} --keep")));
            line
        }
        _ => {
            let mut line = Map::new();
            line.insert("type".into(), Value::String("command".into()));
            line.insert("command".into(), Value::String(tap));
            line
        }
    };
    m.insert("statusLine".into(), Value::Object(line));
    Ok(Plan::Write {
        text: to_text(m),
        previous,
    })
}

/// Remove ccbar's status line, putting back the one it replaced (if any).
pub fn plan_disconnect(
    existing: Option<&str>,
    previous: Option<&Value>,
) -> Result<Plan, SettingsError> {
    if existing.is_none() {
        return Ok(Plan::Nothing);
    }
    let mut m = parse(existing)?;
    if !status_command(&m).is_some_and(is_ours) {
        return Ok(Plan::Nothing);
    }
    match previous {
        Some(p) => m.insert("statusLine".into(), p.clone()),
        None => m.remove("statusLine"),
    };
    Ok(Plan::Write {
        text: to_text(m),
        previous: None,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    const CLI: &str = "/Applications/CCBar.app/Contents/MacOS/ccbar-cli";

    fn written(p: Plan) -> (Value, Option<Value>) {
        match p {
            Plan::Write { text, previous } => {
                assert!(text.ends_with('\n'));
                (serde_json::from_str(&text).unwrap(), previous)
            }
            Plan::Nothing => panic!("expected a write"),
        }
    }

    fn ours() -> Value {
        json!({"type": "command", "command": format!("{CLI} tap")})
    }

    #[test]
    fn connect_without_a_file() {
        let (v, prev) = written(plan_connect(None, CLI, false).unwrap());
        assert_eq!(v, json!({"statusLine": ours()}));
        assert_eq!(prev, None);
    }

    #[test]
    fn connect_an_empty_file() {
        for t in ["", "  \n", "{}"] {
            let (v, _) = written(plan_connect(Some(t), CLI, false).unwrap());
            assert_eq!(v, json!({"statusLine": ours()}), "input {t:?}");
        }
    }

    #[test]
    fn connect_keeps_other_settings_in_order() {
        let t = r#"{"zeta": 1, "permissions": {"allow": ["x"]}, "alpha": "日本語"}"#;
        let p = plan_connect(Some(t), CLI, false).unwrap();
        let Plan::Write { text, .. } = &p else {
            panic!()
        };
        // Existing keys keep their order; ours goes last
        let z = text.find("zeta").unwrap();
        let a = text.find("alpha").unwrap();
        let s = text.find("statusLine").unwrap();
        assert!(z < a && a < s, "{text}");
        assert!(text.contains("日本語"));
        let (v, _) = written(p);
        assert_eq!(v["permissions"], json!({"allow": ["x"]}));
        assert_eq!(v["statusLine"], ours());
    }

    #[test]
    fn connect_when_already_connected_does_nothing() {
        let t = json!({"statusLine": {"type": "command", "command": "ccbar tap"}}).to_string();
        assert_eq!(plan_connect(Some(&t), CLI, false), Ok(Plan::Nothing));
        assert_eq!(plan_connect(Some(&t), CLI, true), Ok(Plan::Nothing));
    }

    #[test]
    fn connect_does_not_replace_another_status_line() {
        let t = json!({"statusLine": {"type": "command", "command": "~/my-line.sh"}}).to_string();
        assert_eq!(
            plan_connect(Some(&t), CLI, false),
            Err(SettingsError::OtherStatusLine)
        );
    }

    #[test]
    fn connect_can_keep_another_status_line() {
        let old = json!({"type": "command", "command": "~/my-line.sh", "padding": 2});
        let t = json!({"statusLine": old}).to_string();
        let (v, prev) = written(plan_connect(Some(&t), CLI, true).unwrap());
        assert_eq!(
            v["statusLine"],
            json!({"type": "command", "command": format!("{CLI} tap --keep"), "padding": 2})
        );
        assert_eq!(prev, Some(old));
    }

    #[test]
    fn connect_refuses_broken_json() {
        for t in ["{", "{\"a\": }", "[1, 2]", "\"text\"", "// comment\n{}"] {
            assert_eq!(
                plan_connect(Some(t), CLI, false),
                Err(SettingsError::Invalid),
                "input {t:?}"
            );
            assert_eq!(
                plan_disconnect(Some(t), None),
                Err(SettingsError::Invalid),
                "input {t:?}"
            );
        }
    }

    #[test]
    fn connect_quotes_paths_with_spaces() {
        let (v, _) = written(plan_connect(None, "/Users/a b/CCBar.app/ccbar-cli", false).unwrap());
        assert_eq!(
            v["statusLine"]["command"],
            "'/Users/a b/CCBar.app/ccbar-cli' tap"
        );
        assert_eq!(shell_quote("it's"), r"'it'\''s'");
        assert_eq!(shell_quote(CLI), CLI);
    }

    #[test]
    fn disconnect_removes_ours_and_keeps_the_rest() {
        let t = json!({"model": "x", "statusLine": ours()}).to_string();
        let (v, _) = written(plan_disconnect(Some(&t), None).unwrap());
        assert_eq!(v, json!({"model": "x"}));
    }

    #[test]
    fn disconnect_puts_back_the_previous_status_line() {
        let old = json!({"type": "command", "command": "~/my-line.sh"});
        let t = json!({"statusLine": {"type": "command", "command": format!("{CLI} tap --keep")}})
            .to_string();
        let (v, _) = written(plan_disconnect(Some(&t), Some(&old)).unwrap());
        assert_eq!(v, json!({"statusLine": old}));
    }

    #[test]
    fn disconnect_leaves_other_status_lines_alone() {
        let t = json!({"statusLine": {"type": "command", "command": "~/my-line.sh"}}).to_string();
        assert_eq!(plan_disconnect(Some(&t), None), Ok(Plan::Nothing));
        assert_eq!(plan_disconnect(Some("{}"), None), Ok(Plan::Nothing));
        assert_eq!(plan_disconnect(None, None), Ok(Plan::Nothing));
    }
}
