// Language choice and first-launch bookkeeping for CCBar.app.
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
