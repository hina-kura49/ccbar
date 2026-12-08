//! ccbar: shows Claude Code's 7-day usage limit in the macOS menu bar.
//!
//! - `ccbar tap`  : read the status line JSON from stdin and save it to state.json
//! - `ccbar show` : build the menu bar output from state.json and the current time, and
//!   notify when the limit has reset. In live mode, also ask the usage endpoint.
//! - `ccbar live on|off|status` : turn live mode on or off, or print its state as JSON
//! - `ccbar fetch` : ask the usage endpoint once and print the result as JSON
//! - `ccbar doctor` : print what the setup guide needs to know, as JSON

use ccbar::store::{
    claude_statusline_command, notify, now_secs, read_json, read_stdin_limited, write_json_atomic,
};
use ccbar::{
    Config, LiveStatus, Notified, NotifyDecision, State, StatusInput, apply_live, bar_line, live,
    live_due, live_line, merge, needs_write, notify_decision, render,
};
use serde_json::json;

fn tap() {
    let now = now_secs();
    let input = read_stdin_limited()
        .map_err(|e| e.to_string())
        .and_then(|s| serde_json::from_str::<StatusInput>(&s).map_err(|e| e.to_string()));
    match input {
        Ok(input) => {
            let old: State = read_json("state.json");
            let new = merge(old.clone(), &input, now);
            if needs_write(&old, &new)
                && let Err(e) = write_json_atomic("state.json", &new)
            {
                eprintln!("ccbar: cannot write state.json: {e}");
            }
            println!("{}", bar_line(&new, now));
        }
        Err(e) => {
            eprintln!("ccbar: cannot read input: {e}");
            println!("ccbar: --");
        }
    }
}

/// Ask the usage endpoint, save the result and the outcome. Returns the new status.
fn refresh_live(now: u64) -> LiveStatus {
    let mut status: LiveStatus = read_json("live.json");
    status.last_attempt = now;
    match live::fetch(now) {
        Ok(w) => {
            status.last_ok = now;
            status.error = None;
            let state = apply_live(read_json("state.json"), w, now);
            if let Err(e) = write_json_atomic("state.json", &state) {
                eprintln!("ccbar: cannot write state.json: {e}");
            }
        }
        Err(e) => status.error = Some(e.code().to_string()),
    }
    if let Err(e) = write_json_atomic("live.json", &status) {
        eprintln!("ccbar: cannot write live.json: {e}");
    }
    status
}

fn show() {
    let now = now_secs();
    let config: Config = read_json("config.json");
    let mut live_status: LiveStatus = read_json("live.json");
    if live_due(&config, &live_status, now) {
        live_status = refresh_live(now);
    }
    let state: State = read_json("state.json");
    print!(
        "{}",
        render(&state, live_line(&config, &live_status, now), now)
    );

    let mut notified: Notified = read_json("notified.json");
    let mut changed = false;
    for (label, w, rec) in [("7-day limit", state.seven_day, &mut notified.seven_day)] {
        let decision = notify_decision(w, *rec, state.updated_at, now);
        if decision == NotifyDecision::Nothing {
            continue;
        }
        if decision == NotifyDecision::Notify {
            notify("Claude Code", &format!("Your {label} has reset"));
        }
        *rec = w.map(|w| w.resets_at);
        changed = true;
    }
    if changed && let Err(e) = write_json_atomic("notified.json", &notified) {
        eprintln!("ccbar: cannot write notified.json: {e}");
    }
}

fn live_status_json(config: &Config, status: &LiveStatus) -> serde_json::Value {
    json!({
        "live": config.live,
        "last_attempt": status.last_attempt,
        "last_ok": status.last_ok,
        "error": status.error,
    })
}

fn live_cmd(arg: Option<&str>) {
    let mut config: Config = read_json("config.json");
    match arg {
        Some("on") | Some("off") => {
            config.live = arg == Some("on");
            if let Err(e) = write_json_atomic("config.json", &config) {
                eprintln!("ccbar: cannot write config.json: {e}");
            }
            // Turning it on checks right away, so the result is known immediately
            let status = if config.live {
                refresh_live(now_secs())
            } else {
                read_json("live.json")
            };
            println!("{}", live_status_json(&config, &status));
        }
        Some("status") | None => {
            let status: LiveStatus = read_json("live.json");
            println!("{}", live_status_json(&config, &status));
        }
        Some(other) => eprintln!("ccbar: unknown live option: {other}"),
    }
}

/// Fetch the account-wide usage once and print the result as JSON. Never prints the token.
fn fetch_once() {
    match live::fetch(now_secs()) {
        Ok(w) => println!(
            "{}",
            json!({"ok": true, "seven_day": w.map(|w| json!({
                "used_percentage": w.used_percentage, "resets_at": w.resets_at}))})
        ),
        Err(e) => println!("{}", json!({"ok": false, "error": e.code()})),
    }
}

/// What the setup guide needs: is the status line connected, has it sent values, and
/// how is live mode doing.
fn doctor() {
    let command = claude_statusline_command();
    let state: State = read_json("state.json");
    let config: Config = read_json("config.json");
    let status: LiveStatus = read_json("live.json");
    println!(
        "{}",
        json!({
            "statusline_configured": command.as_deref().is_some_and(|c| c.contains("ccbar")),
            "statusline_other": command.as_deref().is_some_and(|c| !c.contains("ccbar")),
            "tapped_at": state.tapped_at,
            "has_value": state.seven_day.is_some(),
            "live": live_status_json(&config, &status),
        })
    );
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    match args.get(1).map(String::as_str) {
        Some("tap") => tap(),
        Some("show") => show(),
        Some("live") => live_cmd(args.get(2).map(String::as_str)),
        Some("fetch") => fetch_once(),
        Some("doctor") => doctor(),
        _ => eprintln!("usage: ccbar tap | show | live [on|off|status] | fetch | doctor"),
    }
    // Always exit 0 so the status line never goes blank
}
