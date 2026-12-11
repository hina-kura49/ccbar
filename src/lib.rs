//! Core logic of ccbar. Only the 7-day window is handled: the 5-hour window is often
//! missing from the status line input, so it is not shown. Side effects (files, processes)
//! live in [`store`].

use jiff::{Timestamp, tz::TimeZone};
use serde::{Deserialize, Serialize};

pub mod live;
pub mod settings;
pub mod store;

// ---- Tunables ----
/// Minimum usage (%) for a reset to be worth a notification.
pub const NOTIFY_THRESHOLD_PERCENT: f64 = 50.0;
/// Do not notify once this many seconds have passed since the reset (avoids stale
/// notifications after waking from sleep).
pub const NOTIFY_MAX_DELAY_SECS: u64 = 10 * 60;
/// If the window is unchanged, skip rewriting state.json within this many seconds.
pub const WRITE_SKIP_SECS: u64 = 60;
/// Values older than this may be behind: sessions that do not run the status line
/// (cloud sessions, Remote Control server mode) still use the same limit. Usage within a
/// window only grows, so an old value is a lower bound.
pub const STALE_SECS: u64 = 3 * 3600;
/// Reset times within this many seconds are treated as the same reset.
pub const SAME_RESET_SECS: u64 = 120;
/// In live mode, ask the usage endpoint at most this often (it is rate limited).
pub const LIVE_INTERVAL_SECS: u64 = 5 * 60;

// ---- Types ----

/// Input: the subset of the status line JSON that ccbar uses.
#[derive(Deserialize)]
pub struct StatusInput {
    pub rate_limits: Option<RateLimits>,
}

#[derive(Deserialize)]
pub struct RateLimits {
    pub seven_day: Option<Window>,
}

/// Shared by the input and the saved state.
#[derive(Serialize, Deserialize, Clone, Copy, Debug, PartialEq)]
pub struct Window {
    pub used_percentage: f64,
    pub resets_at: u64, // Unix seconds
}

/// Saved as state.json.
#[derive(Serialize, Deserialize, Default, Clone, Debug, PartialEq)]
pub struct State {
    pub seven_day: Option<Window>,
    /// Last update from any source (status line or live mode).
    pub updated_at: u64,
    /// Last time the status line sent input (0 if never). Used by the setup guide.
    #[serde(default)]
    pub tapped_at: u64,
}

/// Saved as config.json. Live mode is off unless the user turns it on.
#[derive(Serialize, Deserialize, Default, Clone, Debug, PartialEq)]
pub struct Config {
    #[serde(default)]
    pub live: bool,
}

/// Saved as live.json: the outcome of the last live request.
#[derive(Serialize, Deserialize, Default, Clone, Debug, PartialEq)]
pub struct LiveStatus {
    pub last_attempt: u64,
    pub last_ok: u64,
    /// Error code of the last attempt (`expired`, `no-credentials`, `request-failed`).
    pub error: Option<String>,
}

/// Saved as statusline-previous.json: a status line that was set before ccbar was connected.
/// `ccbar tap --keep` runs it after saving the values, and `ccbar disconnect` puts it back.
#[derive(Serialize, Deserialize, Default, Debug, PartialEq)]
pub struct PreviousStatusLine {
    pub status_line: Option<serde_json::Value>,
}

/// Saved as notified.json.
#[derive(Serialize, Deserialize, Default, Debug, PartialEq)]
pub struct Notified {
    pub seven_day: Option<u64>,
}

// ---- Pure functions ----

/// Overwrite the window only when the new input has it; otherwise keep the previous value.
pub fn merge(mut state: State, input: &StatusInput, now: u64) -> State {
    if let Some(w) = input.rate_limits.as_ref().and_then(|rl| rl.seven_day) {
        state.seven_day = Some(w);
    }
    state.updated_at = now;
    state.tapped_at = now;
    state
}

/// Whether live mode should ask the usage endpoint now.
pub fn live_due(config: &Config, status: &LiveStatus, now: u64) -> bool {
    config.live && now.saturating_sub(status.last_attempt) >= LIVE_INTERVAL_SECS
}

/// Apply a successful live result. The endpoint reports the whole account, so it
/// replaces the saved window.
pub fn apply_live(mut state: State, w: Option<Window>, now: u64) -> State {
    if w.is_some() {
        state.seven_day = w;
    }
    state.updated_at = now;
    state
}

/// The menu line describing live mode, or `None` when it is off.
pub fn live_line(config: &Config, status: &LiveStatus, now: u64) -> Option<String> {
    if !config.live {
        return None;
    }
    Some(match status.error.as_deref() {
        None if status.last_ok > 0 => {
            format!("Live  on, checked {}", ago_text(status.last_ok, now))
        }
        None => "Live  on, checking\u{2026}".to_string(),
        Some("expired") => "Live  paused: open Claude Code to refresh its sign-in".to_string(),
        Some("no-credentials") => {
            "Live  paused: sign in to Claude Code once (Setup Guide\u{2026})".to_string()
        }
        Some(_) => "Live  paused: can't reach the usage service".to_string(),
    })
}

#[derive(Debug, PartialEq)]
pub enum Display {
    Unknown,
    Recovered,
    Used(u32),
    /// The value is old, so actual usage may be higher.
    AtLeast(u32),
}

/// Whether the saved values are old enough that usage may have grown elsewhere.
pub fn is_stale(updated_at: u64, now: u64) -> bool {
    updated_at != 0 && now.saturating_sub(updated_at) >= STALE_SECS
}

/// Decide what to display from the window, when it was last updated and the current time.
pub fn window_display(w: Option<Window>, updated_at: u64, now: u64) -> Display {
    match w {
        None => Display::Unknown,
        Some(w) if now >= w.resets_at => Display::Recovered,
        Some(w) if is_stale(updated_at, now) => Display::AtLeast(w.used_percentage.round() as u32),
        Some(w) => Display::Used(w.used_percentage.round() as u32),
    }
}

pub fn percent_text(d: &Display) -> String {
    match d {
        Display::Unknown => "--".to_string(),
        Display::Recovered => "0%".to_string(),
        Display::Used(p) => format!("{p}%"),
        Display::AtLeast(p) => format!("≥{p}%"),
    }
}

#[derive(Debug, PartialEq)]
pub enum NotifyDecision {
    /// Not reset yet, or already handled. Nothing to record.
    Nothing,
    /// Do not notify, but record this `resets_at` as handled.
    RecordOnly,
    /// Notify and record.
    Notify,
}

/// Decide whether the reset of this window should be notified.
///
/// If the last update came long before the reset, the saved usage may be far below the
/// real one, so the threshold is skipped.
pub fn notify_decision(
    w: Option<Window>,
    notified: Option<u64>,
    updated_at: u64,
    now: u64,
) -> NotifyDecision {
    let Some(w) = w else {
        return NotifyDecision::Nothing;
    };
    // The status line and live mode may report the same reset a few seconds apart
    let same_reset = notified.is_some_and(|n| n.abs_diff(w.resets_at) <= SAME_RESET_SECS);
    if now < w.resets_at || same_reset {
        return NotifyDecision::Nothing;
    }
    let high_enough = w.used_percentage >= NOTIFY_THRESHOLD_PERCENT
        || w.resets_at.saturating_sub(updated_at) >= STALE_SECS;
    let fresh = now - w.resets_at <= NOTIFY_MAX_DELAY_SECS;
    if high_enough && fresh {
        NotifyDecision::Notify
    } else {
        NotifyDecision::RecordOnly
    }
}

/// Format a duration as `3d 5h`, `2h 13m` or `45m` (rounded up to the minute).
pub fn remaining_text(secs: u64) -> String {
    let mins = secs.div_ceil(60);
    let (d, h, m) = (mins / 1440, mins / 60 % 24, mins % 60);
    if d > 0 {
        format!("{d}d {h}h")
    } else if h > 0 {
        format!("{h}h {m}m")
    } else {
        format!("{m}m")
    }
}

/// Reset time: `14:00` on the same day, `Nov 21 09:00` otherwise.
pub fn reset_time_text(resets_at: u64, now: u64) -> String {
    let tz = TimeZone::system();
    let to_zoned =
        |s: u64| Timestamp::from_second(s as i64).map(|t| t.to_zoned_datetime(tz.clone()));
    match (to_zoned(resets_at), to_zoned(now)) {
        (Ok(r), Ok(n)) if r.date() == n.date() => r.strftime("%H:%M").to_string(),
        (Ok(r), _) => r.strftime("%b %-d %H:%M").to_string(),
        _ => "--".to_string(),
    }
}

/// The text shown in the menu bar.
pub fn bar_line(state: &State, now: u64) -> String {
    format!(
        "7d {}",
        percent_text(&window_display(state.seven_day, state.updated_at, now))
    )
}

fn window_row(label: &str, w: Option<Window>, updated_at: u64, now: u64) -> String {
    let d = window_display(w, updated_at, now);
    let pct = percent_text(&d);
    match (d, w) {
        (Display::Used(_) | Display::AtLeast(_), Some(w)) => {
            format!(
                "{label}  {pct}  resets {} (in {})",
                reset_time_text(w.resets_at, now),
                remaining_text(w.resets_at - now)
            )
        }
        (Display::Recovered, _) => format!("{label}  {pct}  reset"),
        _ => format!("{label}  --"),
    }
}

/// How long ago the values were updated: `just now`, `12m ago`, `3h ago`, `2d ago`.
pub fn ago_text(updated_at: u64, now: u64) -> String {
    if updated_at == 0 {
        return "--".to_string();
    }
    let mins = now.saturating_sub(updated_at) / 60;
    match mins {
        0 => "just now".to_string(),
        m if m < 60 => format!("{m}m ago"),
        m if m < 1440 => format!("{}h ago", m / 60),
        m => format!("{}d ago", m / 1440),
    }
}

/// Full output for the menu bar app: the first line is the bar text, and the lines
/// after `---` are the menu items.
pub fn render(state: &State, live: Option<String>, now: u64) -> String {
    let mut out = format!(
        "{}\n---\n{}\nUpdated  {}\n",
        bar_line(state, now),
        window_row("7-day", state.seven_day, state.updated_at, now),
        ago_text(state.updated_at, now)
    );
    if matches!(
        window_display(state.seven_day, state.updated_at, now),
        Display::AtLeast(_)
    ) {
        out.push_str("May be higher: cloud and Remote Control sessions don't report usage\n");
    }
    if let Some(line) = live {
        out.push_str(&line);
        out.push('\n');
    }
    out
}

/// Whether state.json needs rewriting: not if the window is unchanged and it was written recently.
pub fn needs_write(old: &State, new: &State) -> bool {
    old.seven_day != new.seven_day
        || new.updated_at.saturating_sub(old.updated_at) >= WRITE_SKIP_SECS
}

#[cfg(test)]
mod tests {
    use super::*;

    fn w(p: f64, r: u64) -> Window {
        Window {
            used_percentage: p,
            resets_at: r,
        }
    }

    #[test]
    fn display_boundaries() {
        let win = Some(w(23.4, 1000));
        assert_eq!(window_display(None, 0, 0), Display::Unknown);
        assert_eq!(window_display(win, 0, 999), Display::Used(23));
        assert_eq!(window_display(win, 0, 1000), Display::Recovered);
        assert_eq!(window_display(win, 0, 1001), Display::Recovered);
        assert_eq!(window_display(Some(w(22.5, 1000)), 0, 0), Display::Used(23));
    }

    #[test]
    fn merge_keeps_missing_windows() {
        let old = State {
            seven_day: Some(w(40.0, 9)),
            updated_at: 1,
            ..Default::default()
        };
        // An input without the 7-day window (5-hour only) keeps the previous 7-day window
        let input: StatusInput = serde_json::from_str(
            r#"{"rate_limits":{"five_hour":{"used_percentage":20.0,"resets_at":7}},"x":1}"#,
        )
        .unwrap();
        let s = merge(old, &input, 100);
        assert_eq!(s.seven_day, Some(w(40.0, 9)));
        let input: StatusInput = serde_json::from_str(
            r#"{"rate_limits":{"seven_day":{"used_percentage":50.0,"resets_at":20}}}"#,
        )
        .unwrap();
        assert_eq!(merge(s.clone(), &input, 101).seven_day, Some(w(50.0, 20)));
        assert_eq!(s.updated_at, 100);
    }

    #[test]
    fn merge_without_rate_limits_only_bumps_time() {
        let old = State {
            seven_day: Some(w(10.0, 5)),
            updated_at: 1,
            ..Default::default()
        };
        let input: StatusInput = serde_json::from_str("{}").unwrap();
        let s = merge(old, &input, 50);
        assert_eq!(s.seven_day, Some(w(10.0, 5)));
        assert_eq!(s.updated_at, 50);
    }

    #[test]
    fn notify_rules() {
        let win = Some(w(60.0, 1000));
        // Not reset yet
        assert_eq!(
            notify_decision(win, None, 900, 999),
            NotifyDecision::Nothing
        );
        // Right after the reset
        assert_eq!(
            notify_decision(win, None, 900, 1000),
            NotifyDecision::Notify
        );
        // Notify up to exactly 10 minutes, record only after that
        assert_eq!(
            notify_decision(win, None, 900, 1600),
            NotifyDecision::Notify
        );
        assert_eq!(
            notify_decision(win, None, 900, 1601),
            NotifyDecision::RecordOnly
        );
        // Already handled
        assert_eq!(
            notify_decision(win, Some(1000), 900, 1000),
            NotifyDecision::Nothing
        );
        // The same reset reported a second apart is not notified twice
        assert_eq!(
            notify_decision(win, Some(999), 900, 1000),
            NotifyDecision::Nothing
        );
        // A different reset notifies again
        assert_eq!(
            notify_decision(win, Some(500), 900, 1000),
            NotifyDecision::Notify
        );
        // Below the threshold: record only
        assert_eq!(
            notify_decision(Some(w(49.9, 1000)), None, 900, 1000),
            NotifyDecision::RecordOnly
        );
        assert_eq!(
            notify_decision(Some(w(50.0, 1000)), None, 900, 1000),
            NotifyDecision::Notify
        );
        // No window
        assert_eq!(
            notify_decision(None, None, 900, 1000),
            NotifyDecision::Nothing
        );
    }

    #[test]
    fn bar_line_cases() {
        assert_eq!(bar_line(&State::default(), 0), "7d --");
        let s = State {
            seven_day: Some(w(41.0, 2000)),
            updated_at: 1,
            ..Default::default()
        };
        assert_eq!(bar_line(&s, 1000), "7d 41%");
        assert_eq!(bar_line(&s, 2000), "7d 0%");
    }

    #[test]
    fn write_skip() {
        let a = State {
            seven_day: Some(w(10.0, 5)),
            updated_at: 100,
            ..Default::default()
        };
        let same = State {
            seven_day: a.seven_day,
            updated_at: 130,
            ..Default::default()
        };
        assert!(!needs_write(&a, &same));
        let later = State {
            seven_day: a.seven_day,
            updated_at: 160,
            ..Default::default()
        };
        assert!(needs_write(&a, &later));
        let changed = State {
            seven_day: Some(w(11.0, 5)),
            updated_at: 101,
            ..Default::default()
        };
        assert!(needs_write(&a, &changed));
    }

    #[test]
    fn remaining() {
        assert_eq!(remaining_text(2 * 3600 + 13 * 60), "2h 13m");
        assert_eq!(remaining_text(45 * 60), "45m");
        assert_eq!(remaining_text(1), "1m");
        assert_eq!(remaining_text(3 * 86400 + 5 * 3600 + 60), "3d 5h");
    }

    #[test]
    fn stale_values_are_lower_bounds() {
        let win = Some(w(41.0, 100_000));
        // Fresh: plain value
        assert_eq!(
            window_display(win, 1000, 1000 + STALE_SECS - 1),
            Display::Used(41)
        );
        // Old: shown as "at least"
        assert_eq!(
            window_display(win, 1000, 1000 + STALE_SECS),
            Display::AtLeast(41)
        );
        // Never updated is not "stale"
        assert!(!is_stale(0, 50_000));
        // After the reset, old values do not matter
        assert_eq!(window_display(win, 1000, 100_000), Display::Recovered);

        let s = State {
            seven_day: win,
            updated_at: 1000,
            ..Default::default()
        };
        let now = 1000 + STALE_SECS;
        assert_eq!(bar_line(&s, now), "7d \u{2265}41%");
        let out = render(&s, None, now);
        assert!(out.contains("Updated  3h ago"));
        assert!(out.contains("May be higher"));
        assert!(!render(&s, None, 1000).contains("May be higher"));
    }

    #[test]
    fn notify_ignores_threshold_when_last_update_was_long_before_reset() {
        let low = Some(w(20.0, 100_000));
        // Updated right before the reset: the low value is trusted
        assert_eq!(
            notify_decision(low, None, 100_000 - 60, 100_000),
            NotifyDecision::RecordOnly
        );
        // Updated long before the reset: usage may have grown elsewhere, so notify
        assert_eq!(
            notify_decision(low, None, 100_000 - STALE_SECS, 100_000),
            NotifyDecision::Notify
        );
    }

    #[test]
    fn ago() {
        assert_eq!(ago_text(0, 100), "--");
        assert_eq!(ago_text(100, 159), "just now");
        assert_eq!(ago_text(100, 100 + 12 * 60), "12m ago");
        assert_eq!(ago_text(100, 100 + 3 * 3600 + 59), "3h ago");
        assert_eq!(ago_text(100, 100 + 2 * 86400), "2d ago");
    }

    #[test]
    fn live_rules() {
        let on = Config { live: true };
        let off = Config::default();
        let fresh = LiveStatus::default();
        assert!(live_due(&on, &fresh, 1000));
        assert!(!live_due(&off, &fresh, 1000));
        let tried = LiveStatus {
            last_attempt: 1000,
            ..Default::default()
        };
        assert!(!live_due(&on, &tried, 1000 + LIVE_INTERVAL_SECS - 1));
        assert!(live_due(&on, &tried, 1000 + LIVE_INTERVAL_SECS));

        // A live result replaces the window but keeps the tap time
        let old = State {
            seven_day: Some(w(10.0, 5000)),
            updated_at: 1,
            tapped_at: 1,
        };
        let s = apply_live(old.clone(), Some(w(40.0, 5000)), 900);
        assert_eq!(s.seven_day, Some(w(40.0, 5000)));
        assert_eq!((s.updated_at, s.tapped_at), (900, 1));
        // No 7-day window in the response: keep the old one
        assert_eq!(apply_live(old, None, 900).seven_day, Some(w(10.0, 5000)));
    }

    #[test]
    fn live_menu_line() {
        let on = Config { live: true };
        assert_eq!(
            live_line(&Config::default(), &LiveStatus::default(), 0),
            None
        );
        let ok = LiveStatus {
            last_attempt: 100,
            last_ok: 100,
            error: None,
        };
        assert_eq!(
            live_line(&on, &ok, 100 + 120).as_deref(),
            Some("Live  on, checked 2m ago")
        );
        let expired = LiveStatus {
            error: Some("expired".into()),
            ..ok
        };
        assert!(
            live_line(&on, &expired, 0)
                .unwrap()
                .contains("open Claude Code")
        );
        let s = State::default();
        assert!(render(&s, Some("Live  x".into()), 0).ends_with("Live  x\n"));
    }
}
