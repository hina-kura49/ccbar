//! Live mode: ask Claude's usage endpoint for the account-wide limit, so usage from
//! cloud and Remote Control sessions shows up too.
//!
//! It reuses the access token Claude Code keeps in the login keychain. ccbar never
//! refreshes the token (that would rotate it and could sign Claude Code out): when it
//! has expired, live mode is skipped until Claude Code refreshes it.
//! The token is passed to curl on stdin, never on the command line.

use crate::Window;
use jiff::Timestamp;
use serde::Deserialize;
use std::io::Write;
use std::process::{Command, Stdio};

pub const USAGE_URL: &str = "https://api.anthropic.com/api/oauth/usage";
const KEYCHAIN_SERVICE: &str = "Claude Code-credentials";
const OAUTH_BETA: &str = "oauth-2025-04-20";

#[derive(Debug, PartialEq)]
pub enum LiveError {
    /// No Claude Code login in the keychain, or access was denied.
    NoCredentials,
    /// The saved token has expired; Claude Code refreshes it on its next run.
    Expired,
    /// The request failed (network, HTTP status, or unexpected response).
    Request(String),
}

impl LiveError {
    pub fn code(&self) -> &'static str {
        match self {
            LiveError::NoCredentials => "no-credentials",
            LiveError::Expired => "expired",
            LiveError::Request(_) => "request-failed",
        }
    }
}

#[derive(Deserialize)]
struct Credentials {
    #[serde(rename = "claudeAiOauth")]
    oauth: Option<OAuth>,
}

#[derive(Deserialize)]
struct OAuth {
    #[serde(rename = "accessToken")]
    access_token: String,
    /// Milliseconds since the epoch.
    #[serde(rename = "expiresAt")]
    expires_at: Option<u64>,
}

/// Pull the access token out of the keychain JSON, refusing expired tokens.
fn token_from_credentials(json: &str, now: u64) -> Result<String, LiveError> {
    let creds: Credentials = serde_json::from_str(json).map_err(|_| LiveError::NoCredentials)?;
    let oauth = creds.oauth.ok_or(LiveError::NoCredentials)?;
    if let Some(ms) = oauth.expires_at
        && ms / 1000 <= now + 60
    {
        return Err(LiveError::Expired);
    }
    if oauth.access_token.is_empty() {
        return Err(LiveError::NoCredentials);
    }
    Ok(oauth.access_token)
}

#[derive(Deserialize)]
struct UsageResponse {
    seven_day: Option<UsageWindow>,
}

#[derive(Deserialize)]
struct UsageWindow {
    utilization: Option<f64>,
    resets_at: Option<String>,
}

/// Parse the usage response into the 7-day window. `Ok(None)` means the plan reports no
/// 7-day window.
pub fn parse_usage(body: &str) -> Result<Option<Window>, LiveError> {
    let resp: UsageResponse = serde_json::from_str(body)
        .map_err(|e| LiveError::Request(format!("unexpected response: {e}")))?;
    let Some(w) = resp.seven_day else {
        return Ok(None);
    };
    let (Some(used), Some(resets)) = (w.utilization, w.resets_at) else {
        return Ok(None);
    };
    // The endpoint sends fractional seconds (e.g. `01:59:59.9`): round to the nearest
    // second so it matches the status line value.
    let resets_ms = resets
        .parse::<Timestamp>()
        .map_err(|e| LiveError::Request(format!("bad resets_at: {e}")))?
        .as_millisecond();
    let resets_at = (resets_ms + 500).div_euclid(1000);
    Ok(Some(Window {
        used_percentage: used,
        resets_at: resets_at.max(0) as u64,
    }))
}

/// Whether the login keychain has an item for this service and the current user.
/// Only the item's attributes are looked up: without `-w`/`-g`, `security` neither decrypts
/// nor prints the secret, so this never shows a permission prompt and never sees the token.
fn keychain_item_exists(service: &str) -> bool {
    let user = std::env::var("USER").unwrap_or_default();
    Command::new("/usr/bin/security")
        .args(["find-generic-password", "-a", &user, "-s", service])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .is_ok_and(|s| s.success())
}

/// Whether Claude Code has saved a sign-in on this Mac, which live mode needs. People who use
/// Claude Code only in the cloud have none until they sign in once in a terminal.
/// Checks only that the keychain item exists; its contents are never read.
pub fn login_key_exists() -> bool {
    keychain_item_exists(KEYCHAIN_SERVICE)
}

fn read_keychain() -> Result<String, LiveError> {
    let user = std::env::var("USER").unwrap_or_default();
    let out = Command::new("/usr/bin/security")
        .args([
            "find-generic-password",
            "-a",
            &user,
            "-s",
            KEYCHAIN_SERVICE,
            "-w",
        ])
        .stdin(Stdio::null())
        .stderr(Stdio::null())
        .output()
        .map_err(|_| LiveError::NoCredentials)?;
    if !out.status.success() {
        return Err(LiveError::NoCredentials);
    }
    String::from_utf8(out.stdout)
        .map(|s| s.trim().to_string())
        .map_err(|_| LiveError::NoCredentials)
}

/// GET the usage endpoint with curl. The token goes in a curl config on stdin.
fn request(token: &str) -> Result<String, LiveError> {
    if token.contains(['"', '\\', '\n', '\r']) {
        return Err(LiveError::NoCredentials);
    }
    let mut child = Command::new("/usr/bin/curl")
        .args([
            "--silent",
            "--show-error",
            "--max-time",
            "15",
            "--write-out",
            "\n%{http_code}",
            "--config",
            "-",
        ])
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .map_err(|e| LiveError::Request(format!("cannot run curl: {e}")))?;
    let config = format!(
        "url = \"{USAGE_URL}\"\nheader = \"Authorization: Bearer {token}\"\nheader = \"anthropic-beta: {OAUTH_BETA}\"\nheader = \"Accept: application/json\"\nuser-agent = \"ccbar/{}\"\n",
        env!("CARGO_PKG_VERSION")
    );
    if let Some(mut stdin) = child.stdin.take() {
        let _ = stdin.write_all(config.as_bytes());
    }
    let out = child
        .wait_with_output()
        .map_err(|e| LiveError::Request(e.to_string()))?;
    let text = String::from_utf8_lossy(&out.stdout).to_string();
    let (body, code) = text.rsplit_once('\n').unwrap_or(("", text.as_str()));
    match code.trim() {
        "200" => Ok(body.to_string()),
        "401" | "403" => Err(LiveError::Expired),
        "000" => Err(LiveError::Request(format!(
            "network error: {}",
            String::from_utf8_lossy(&out.stderr).trim()
        ))),
        other => Err(LiveError::Request(format!("HTTP {other}"))),
    }
}

/// Fetch the account-wide 7-day window.
pub fn fetch(now: u64) -> Result<Option<Window>, LiveError> {
    let creds = read_keychain()?;
    let token = token_from_credentials(&creds, now)?;
    parse_usage(&request(&token)?)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn token_rules() {
        let ok = r#"{"claudeAiOauth":{"accessToken":"t","expiresAt":2000000}}"#;
        assert_eq!(token_from_credentials(ok, 1000), Ok("t".to_string()));
        // Expires within a minute: treated as expired
        assert_eq!(token_from_credentials(ok, 1950), Err(LiveError::Expired));
        assert_eq!(
            token_from_credentials("{}", 0),
            Err(LiveError::NoCredentials)
        );
        assert_eq!(
            token_from_credentials("not json", 0),
            Err(LiveError::NoCredentials)
        );
        let no_expiry = r#"{"claudeAiOauth":{"accessToken":"t"}}"#;
        assert_eq!(token_from_credentials(no_expiry, 5), Ok("t".to_string()));
    }

    #[test]
    fn missing_keychain_item() {
        assert!(!keychain_item_exists("ccbar-test-no-such-item-7f3a9c"));
    }

    #[test]
    fn parse() {
        let body = r#"{"five_hour":{"utilization":12.0,"resets_at":"2026-12-08T15:00:00Z"},
            "seven_day":{"utilization":41.5,"resets_at":"2026-12-12T03:00:00.123+00:00"},"x":null}"#;
        let w = parse_usage(body).unwrap().unwrap();
        assert_eq!(w.used_percentage, 41.5);
        assert_eq!(
            w.resets_at,
            "2026-12-12T03:00:00Z"
                .parse::<Timestamp>()
                .unwrap()
                .as_second() as u64
        );
        let rounded = r#"{"seven_day":{"utilization":1.0,"resets_at":"2026-12-12T02:59:59.6Z"}}"#;
        assert_eq!(
            parse_usage(rounded).unwrap().unwrap().resets_at,
            "2026-12-12T03:00:00Z"
                .parse::<Timestamp>()
                .unwrap()
                .as_second() as u64
        );
        assert_eq!(parse_usage(r#"{"seven_day":null}"#), Ok(None));
        assert_eq!(
            parse_usage(r#"{"seven_day":{"utilization":null,"resets_at":null}}"#),
            Ok(None)
        );
        assert!(parse_usage("<html>").is_err());
    }
}
