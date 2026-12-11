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

// How Claude Code is used: the Terminal unless the person chose otherwise
let modeSuite = suite + "-mode"
let modes = UserDefaults(suiteName: modeSuite)!
modes.removePersistentDomain(forName: modeSuite)
check(loadUseMode(modes) == .terminal, "no choice yet -> Terminal")
saveUseMode(.cloud, modes)
check(loadUseMode(modes) == .cloud, "the cloud choice is remembered")
check(loadUseMode(UserDefaults(suiteName: modeSuite)!) == .cloud, "the choice survives a new defaults object")
saveUseMode(.terminal, modes)
check(loadUseMode(modes) == .terminal, "the choice can be changed back")
modes.set("something-else", forKey: useModeKey)
check(loadUseMode(modes) == .terminal, "an unknown value -> Terminal")
modes.removePersistentDomain(forName: modeSuite)

// Terminal users connect the status line; cloud users turn on live usage instead
let terminalFlow = guideFlow(.terminal)
let cloudFlow = guideFlow(.cloud)
check(terminalFlow.contains(.connect) && !terminalFlow.contains(.live), "Terminal flow connects the status line")
check(cloudFlow.contains(.live) && !cloudFlow.contains(.connect), "cloud flow skips connecting and asks about live usage")
check(cloudFlow.firstIndex(of: .signIn)! < cloudFlow.firstIndex(of: .live)!, "cloud users sign in before live usage")
check(terminalFlow.prefix(2) == [.welcome, .choose] && cloudFlow.prefix(2) == [.welcome, .choose], "both start with welcome and the question")
check(terminalFlow.count == cloudFlow.count, "both flows have the same number of pages, so the dots don't jump")
check(terminalFlow.last == .done && cloudFlow.last == .done, "both end on done")

// What counts as signed in depends on the choice
check(signInDone(.terminal, accountSignedIn: true, loginKey: false), "Terminal: the account is enough")
check(!signInDone(.terminal, accountSignedIn: false, loginKey: true), "Terminal: needs the account")
check(signInDone(.cloud, accountSignedIn: false, loginKey: true), "cloud: the saved sign-in is enough")
check(!signInDone(.cloud, accountSignedIn: true, loginKey: false), "cloud: needs the saved sign-in for live usage")

if failures > 0 {
    print("\(failures) failed")
    exit(1)
}
print("all passed")
