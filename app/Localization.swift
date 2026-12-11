// Language choice, first-launch bookkeeping and the guide's page order for CCBar.app.
// Foundation only, so app/test.sh can test it without AppKit.
import Foundation

/// The language of the app's own text (menu items and the guide).
enum Lang: Equatable {
    case en, ja

    /// Japanese when the Mac's first preferred language is Japanese, English otherwise.
    static func from(preferredLanguages: [String]) -> Lang {
        (preferredLanguages.first ?? "").lowercased().hasPrefix("ja") ? .ja : .en
    }

    static var current: Lang { from(preferredLanguages: Locale.preferredLanguages) }

    /// Pick the text for this language.
    func pick(_ en: String, _ ja: String) -> String {
        self == .ja ? ja : en
    }
}

let lang = Lang.current

/// The English or Japanese text, depending on the Mac's language.
func tr(_ en: String, _ ja: String) -> String { lang.pick(en, ja) }

let guideShownKey = "setupGuideShown"

/// True only the first time it is called for these defaults: whether the guide should open by itself
/// at launch. It records the answer right away, so the guide never opens by itself again, even if
/// the app quits while it is open. The guide can still be opened from the menu.
func takeFirstLaunchGuide(_ defaults: UserDefaults) -> Bool {
    guard !defaults.bool(forKey: guideShownKey) else { return false }
    defaults.set(true, forKey: guideShownKey)
    return true
}

// MARK: - How Claude Code is used

/// Where the person uses Claude Code, chosen on the guide's second page.
/// - terminal: in the Terminal on this Mac. The status line sends the numbers.
/// - cloud: only in the browser (Claude Code on the web), with Remote Control or on other devices.
///   Nothing runs the status line on this Mac, so CCBar gets the numbers through live usage,
///   which needs Claude Code's sign-in on this Mac (one sign-in in the Terminal).
enum UseMode: String {
    case terminal, cloud
}

let useModeKey = "useMode"

/// The saved choice. Before anyone chooses, the Terminal (the way most people use it).
func loadUseMode(_ defaults: UserDefaults) -> UseMode {
    UseMode(rawValue: defaults.string(forKey: useModeKey) ?? "") ?? .terminal
}

func saveUseMode(_ mode: UseMode, _ defaults: UserDefaults) {
    defaults.set(mode.rawValue, forKey: useModeKey)
}

/// The pages of the setup guide.
enum GuidePage: Equatable {
    case welcome, choose, signIn, connect, live, menuBar, done
}

/// The guide's pages, in order. Terminal users connect the status line; cloud users skip that
/// and turn on live usage instead. Terminal users reach the live page only from the menu.
func guideFlow(_ mode: UseMode) -> [GuidePage] {
    switch mode {
    case .terminal: return [.welcome, .choose, .signIn, .connect, .menuBar, .done]
    case .cloud: return [.welcome, .choose, .signIn, .live, .menuBar, .done]
    }
}

/// Whether the sign-in page can show its check mark. Terminal users need a Claude Code account
/// on this Mac (`claude_signed_in` from `ccbar doctor`). Cloud users need the saved sign-in that
/// live usage sends (`login_key`: only whether it exists; CCBar never reads it here).
func signInDone(_ mode: UseMode, accountSignedIn: Bool, loginKey: Bool) -> Bool {
    mode == .cloud ? loginKey : accountSignedIn
}
