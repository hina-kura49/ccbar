// Tests for app/Localization.swift. Run with ./app/test.sh (no Xcode project or XCTest needed).
import Foundation

var failures = 0

func check(_ ok: Bool, _ name: String, line: Int = #line) {
    if ok {
        print("ok   \(name)")
    } else {
        print("FAIL \(name) (line \(line))")
        failures += 1
    }
}

// The language follows the Mac's first preferred language
check(Lang.from(preferredLanguages: ["ja-JP", "en-US"]) == .ja, "Japanese first -> Japanese")
check(Lang.from(preferredLanguages: ["ja"]) == .ja, "plain ja -> Japanese")
check(Lang.from(preferredLanguages: ["JA-jp"]) == .ja, "case does not matter")
check(Lang.from(preferredLanguages: ["en-US", "ja-JP"]) == .en, "English first -> English")
check(Lang.from(preferredLanguages: ["fr-FR"]) == .en, "other languages -> English")
check(Lang.from(preferredLanguages: []) == .en, "no languages -> English")
check(Lang.ja.pick("Next", "次へ") == "次へ", "pick Japanese")
check(Lang.en.pick("Next", "次へ") == "Next", "pick English")

// The guide opens by itself only on first launch, and that is remembered
let suite = "ccbar-tests-\(ProcessInfo.processInfo.processIdentifier)"
let defaults = UserDefaults(suiteName: suite)!
defaults.removePersistentDomain(forName: suite)
check(takeFirstLaunchGuide(defaults), "first launch opens the guide")
check(defaults.bool(forKey: guideShownKey), "first launch is recorded")
check(!takeFirstLaunchGuide(defaults), "second launch does not")
check(!takeFirstLaunchGuide(UserDefaults(suiteName: suite)!), "the record survives a new defaults object")
defaults.removePersistentDomain(forName: suite)

// Users of older versions already saw the guide (same key), so it does not open again for them
let old = UserDefaults(suiteName: suite + "-old")!
old.set(true, forKey: "setupGuideShown")
check(!takeFirstLaunchGuide(old), "an earlier version's record is respected")
old.removePersistentDomain(forName: suite + "-old")

if failures > 0 {
    print("\(failures) failed")
    exit(1)
}
print("all passed")
