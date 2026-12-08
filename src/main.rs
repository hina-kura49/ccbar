//! ccbar: shows Claude Code's 7-day usage limit in the macOS menu bar.
//!
//! - `ccbar tap`  : read the status line JSON from stdin and save it to state.json
//! - `ccbar show` : build the menu bar output from state.json and the current time, and
//!   notify when the limit has reset

use ccbar::store::{notify, now_secs, read_json, read_stdin_limited, write_json_atomic};
use ccbar::{
    Notified, NotifyDecision, State, StatusInput, bar_line, merge, needs_write, notify_decision,
    render,
};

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

fn show() {
    let now = now_secs();
    let state: State = read_json("state.json");
    print!("{}", render(&state, now));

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

fn main() {
    match std::env::args().nth(1).as_deref() {
        Some("tap") => tap(),
        Some("show") => show(),
        _ => eprintln!("usage: ccbar tap | ccbar show"),
    }
    // Always exit 0 so the status line never goes blank
}
