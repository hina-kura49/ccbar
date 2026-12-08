// CCBar.app: a tiny menu bar app that shows the output of ccbar.
// Every 30 seconds it runs the bundled `ccbar show`; the first line becomes the bar text
// and the lines after `---` become menu items.
// On first launch it registers itself as a login item (can be turned off from the menu)
// and opens the setup guide.
import AppKit
import ServiceManagement

let refreshSeconds: TimeInterval = 30
let loginAskedKey = "loginItemRegistered"
let guideShownKey = "setupGuideShown"

/// Run the CLI and return its stdout.
func runCLI(_ path: String, _ args: [String]) -> String? {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return nil }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return String(data: data, encoding: .utf8)
}

/// Run the CLI and parse its stdout as a JSON object.
func runCLIJSON(_ path: String, _ args: [String]) -> [String: Any]? {
    guard let out = runCLI(path, args), let data = out.data(using: .utf8) else { return nil }
    return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var timer: Timer?
    private var lines: [String] = []
    private var guide: SetupGuide?
    let ccbarPath: String = {
        Bundle.main.url(forAuxiliaryExecutable: "ccbar-cli")?.path
            ?? (NSHomeDirectory() + "/.cargo/bin/ccbar")
    }()

    func applicationDidFinishLaunching(_ notification: Notification) {
        item.button?.title = "7d …"
        item.button?.font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        registerLoginItemOnce()
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: refreshSeconds, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        // Refresh right after waking from sleep
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.refresh() }
        if !UserDefaults.standard.bool(forKey: guideShownKey) {
            UserDefaults.standard.set(true, forKey: guideShownKey)
            showGuide()
        }
    }

    private func registerLoginItemOnce() {
        guard !UserDefaults.standard.bool(forKey: loginAskedKey) else { return }
        try? SMAppService.mainApp.register()
        UserDefaults.standard.set(true, forKey: loginAskedKey)
    }

    func refresh() {
        DispatchQueue.global(qos: .utility).async { [ccbarPath] in
            let out = runCLI(ccbarPath, ["show"])
            DispatchQueue.main.async { self.apply(out) }
        }
    }

    private func apply(_ out: String?) {
        guard let out else {
            item.button?.title = "ccbar ?"
            lines = ["ccbar not found: \(ccbarPath)"]
            return
        }
        let all = out.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        item.button?.title = all.first ?? "7d --"
        if let sep = all.firstIndex(of: "---") {
            lines = all[(sep + 1)...].filter { !$0.isEmpty }
        } else {
            lines = []
        }
    }

    private var liveOn: Bool {
        (runCLIJSON(ccbarPath, ["live", "status"])?["live"] as? Bool) ?? false
    }

    // Rebuild the menu each time it opens so the toggles are current
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        for line in lines {
            let mi = NSMenuItem(title: line, action: nil, keyEquivalent: "")
            mi.isEnabled = false
            menu.addItem(mi)
        }
        menu.addItem(.separator())
        let refreshItem = NSMenuItem(title: "Refresh Now", action: #selector(refreshNow), keyEquivalent: "r")
        refreshItem.target = self
        menu.addItem(refreshItem)
        let live = NSMenuItem(title: "Live Usage (All Sessions)", action: #selector(toggleLive), keyEquivalent: "")
        live.target = self
        live.state = liveOn ? .on : .off
        menu.addItem(live)
        let login = NSMenuItem(title: "Launch at Login", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        let guideItem = NSMenuItem(title: "Setup Guide…", action: #selector(openGuide), keyEquivalent: "")
        guideItem.target = self
        menu.addItem(guideItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit CCBar", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    @objc private func refreshNow() { refresh() }

    @objc private func toggleLive() {
        let turnOn = !liveOn
        if turnOn {
            // Explain what it does before reading the sign-in for the first time
            showGuide(page: .live)
            return
        }
        DispatchQueue.global(qos: .utility).async { [ccbarPath] in
            _ = runCLI(ccbarPath, ["live", "off"])
            DispatchQueue.main.async { self.refresh() }
        }
    }

    @objc private func toggleLogin() {
        let svc = SMAppService.mainApp
        if svc.status == .enabled {
            try? svc.unregister()
        } else {
            try? svc.register()
        }
    }

    @objc private func openGuide() { showGuide() }

    func showGuide(page: SetupGuide.Page = .welcome) {
        if guide == nil {
            guide = SetupGuide(ccbarPath: ccbarPath) { [weak self] in self?.refresh() }
        }
        guide?.show(page: page)
    }
}

// MARK: - Setup guide

/// A small window that walks through connecting Claude Code and, optionally, live usage.
final class SetupGuide: NSObject, NSWindowDelegate {
    enum Page: Int, CaseIterable { case welcome, connect, live, done }

    private let ccbarPath: String
    private let onChange: () -> Void
    private let window: NSWindow
    private var page: Page = .welcome
    private var poll: Timer?

    private let stepLabel = NSTextField(labelWithString: "")
    private let titleLabel = NSTextField(labelWithString: "")
    private let body = NSStackView()
    private let backButton = NSButton(title: "Back", target: nil, action: nil)
    private let nextButton = NSButton(title: "Next", target: nil, action: nil)

    // Widgets updated while a page is open
    private var statusLabel: NSTextField?
    private var liveButton: NSButton?

    init(ccbarPath: String, onChange: @escaping () -> Void) {
        self.ccbarPath = ccbarPath
        self.onChange = onChange
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 420),
            styleMask: [.titled, .closable],
            backing: .buffered, defer: false)
        super.init()
        window.title = "CCBar Setup"
        window.isReleasedWhenClosed = false
        window.delegate = self
        buildFrame()
    }

    private var snippet: String {
        """
        {
          "statusLine": {
            "type": "command",
            "command": "\(ccbarPath) tap"
          }
        }
        """
    }

    private func buildFrame() {
        stepLabel.textColor = .secondaryLabelColor
        stepLabel.font = .systemFont(ofSize: 11)
        titleLabel.font = .boldSystemFont(ofSize: 20)
        body.orientation = .vertical
        body.alignment = .leading
        body.spacing = 10

        backButton.target = self
        backButton.action = #selector(back)
        nextButton.target = self
        nextButton.action = #selector(next)
        nextButton.keyEquivalent = "\r"
        let buttons = NSStackView(views: [NSView(), backButton, nextButton])
        buttons.orientation = .horizontal

        let root = NSStackView(views: [stepLabel, titleLabel, body, NSView(), buttons])
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 12
        root.edgeInsets = NSEdgeInsets(top: 24, left: 28, bottom: 20, right: 28)
        root.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView()
        content.addSubview(root)
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            root.topAnchor.constraint(equalTo: content.topAnchor),
            root.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            buttons.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -56),
            body.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -56),
        ])
        window.contentView = content
    }

    func show(page: Page) {
        render(page)
        window.center()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        poll?.invalidate()
        poll = nil
    }

    // MARK: Pages

    private func render(_ p: Page) {
        page = p
        poll?.invalidate()
        poll = nil
        statusLabel = nil
        liveButton = nil
        body.arrangedSubviews.forEach { $0.removeFromSuperview() }
        stepLabel.stringValue = "Step \(p.rawValue + 1) of \(Page.allCases.count)"
        backButton.isHidden = p == .welcome
        nextButton.title = p == .done ? "Done" : "Next"

        switch p {
        case .welcome:
            titleLabel.stringValue = "Welcome to CCBar"
            addText("CCBar shows how much of your Claude Code 7-day limit you have used, right in the menu bar, and tells you when it resets.")
            addText("This guide takes about a minute:")
            addText("1. Connect Claude Code so it can send its usage to CCBar.\n2. Optionally turn on live usage, which also counts cloud and Remote Control sessions.")
        case .connect:
            titleLabel.stringValue = "Connect Claude Code"
            addText("Claude Code passes its usage to a “status line” command. Add this to ~/.claude/settings.json (create the file if it doesn't exist):")
            let code = NSTextField(wrappingLabelWithString: snippet)
            code.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
            code.isSelectable = true
            code.drawsBackground = true
            code.backgroundColor = .textBackgroundColor
            body.addArrangedSubview(code)
            let copy = NSButton(title: "Copy Setting", target: self, action: #selector(copySnippet))
            let open = NSButton(title: "Open settings.json", target: self, action: #selector(openSettings))
            body.addArrangedSubview(NSStackView(views: [copy, open]))
            addText("If you already use a status line, keep it and pipe the same input to “ccbar-cli tap” from your script (see the README).", secondary: true)
            statusLabel = addText("Checking…")
            startPolling(checkConnection)
        case .live:
            titleLabel.stringValue = "Live usage (optional)"
            addText("Cloud sessions and sessions started by “claude remote-control” don't run the status line, so their usage only shows up later. Live usage asks Claude for your account's usage every 5 minutes instead, so every session counts.")
            addText("How it works:\n• It uses the sign-in Claude Code already saved in your keychain. It never refreshes or changes it.\n• It only reads the usage percentage and the reset time. Nothing else is sent or saved.\n• It uses an endpoint that Claude Code itself uses but that isn't publicly documented, so it may stop working after an update. CCBar then falls back to the status line.", secondary: true)
            addText("When you turn it on, macOS may ask whether “security” can use “Claude Code-credentials”. Click Allow (or Always Allow so it doesn't ask again).")
            let button = NSButton(title: "Turn On Live Usage", target: self, action: #selector(toggleLive))
            liveButton = button
            body.addArrangedSubview(button)
            statusLabel = addText("")
            refreshLiveStatus()
        case .done:
            titleLabel.stringValue = "You're all set"
            addText("Click “7d” in the menu bar any time to see the reset time and how long until it resets.")
            addText("You'll get a notification when your 7-day limit resets. You can reopen this guide from the menu: Setup Guide….")
        }
    }

    @discardableResult
    private func addText(_ s: String, secondary: Bool = false) -> NSTextField {
        let t = NSTextField(wrappingLabelWithString: s)
        if secondary { t.textColor = .secondaryLabelColor }
        t.preferredMaxLayoutWidth = 464
        body.addArrangedSubview(t)
        return t
    }

    @objc private func back() {
        if let p = Page(rawValue: page.rawValue - 1) { render(p) }
    }

    @objc private func next() {
        if let p = Page(rawValue: page.rawValue + 1) {
            render(p)
        } else {
            window.close()
        }
    }

    // MARK: Connect

    private func startPolling(_ check: @escaping () -> Void) {
        check()
        poll = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in check() }
    }

    private func checkConnection() {
        DispatchQueue.global(qos: .utility).async { [ccbarPath] in
            let d = runCLIJSON(ccbarPath, ["doctor"]) ?? [:]
            DispatchQueue.main.async {
                guard self.page == .connect, let label = self.statusLabel else { return }
                let configured = d["statusline_configured"] as? Bool ?? false
                let other = d["statusline_other"] as? Bool ?? false
                let tapped = (d["tapped_at"] as? NSNumber)?.intValue ?? 0
                if tapped > 0 {
                    label.stringValue = "✓ Connected: Claude Code has sent its usage."
                    label.textColor = .systemGreen
                    self.onChange()
                } else if configured {
                    label.stringValue = "Setting found. Waiting for Claude Code… Send any message in Claude Code, then it appears here."
                    label.textColor = .labelColor
                } else if other {
                    label.stringValue = "Another status line command is set. Replace it, or pipe its input to ccbar-cli tap."
                    label.textColor = .systemOrange
                } else {
                    label.stringValue = "Not connected yet. Add the setting above, then send a message in Claude Code."
                    label.textColor = .secondaryLabelColor
                }
            }
        }
    }

    @objc private func copySnippet() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(snippet, forType: .string)
    }

    @objc private func openSettings() {
        let dir = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".claude")
        let file = dir.appendingPathComponent("settings.json")
        if !FileManager.default.fileExists(atPath: file.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try? (snippet + "\n").write(to: file, atomically: true, encoding: .utf8)
        }
        NSWorkspace.shared.open([file], withApplicationAt: URL(fileURLWithPath: "/System/Applications/TextEdit.app"),
                                configuration: NSWorkspace.OpenConfiguration())
    }

    // MARK: Live

    private func refreshLiveStatus() {
        DispatchQueue.global(qos: .utility).async { [ccbarPath] in
            let s = runCLIJSON(ccbarPath, ["live", "status"]) ?? [:]
            DispatchQueue.main.async { self.showLive(s) }
        }
    }

    private func showLive(_ s: [String: Any]) {
        guard page == .live, let label = statusLabel, let button = liveButton else { return }
        let on = s["live"] as? Bool ?? false
        button.title = on ? "Turn Off Live Usage" : "Turn On Live Usage"
        button.isEnabled = true
        guard on else {
            label.stringValue = "Live usage is off."
            label.textColor = .secondaryLabelColor
            return
        }
        switch s["error"] as? String {
        case nil:
            label.stringValue = "✓ Live usage is on. The menu bar now counts every session."
            label.textColor = .systemGreen
        case "expired"?:
            label.stringValue = "Claude Code's sign-in has expired. Open Claude Code once; CCBar retries every 5 minutes."
            label.textColor = .systemOrange
        case "no-credentials"?:
            label.stringValue = "Couldn't read Claude Code's sign-in. Sign in to Claude Code with your Claude account, or allow access when macOS asks."
            label.textColor = .systemOrange
        default:
            label.stringValue = "Couldn't reach the usage service. CCBar retries every 5 minutes."
            label.textColor = .systemOrange
        }
    }

    @objc private func toggleLive() {
        guard let button = liveButton else { return }
        let turnOn = button.title.hasPrefix("Turn On")
        button.isEnabled = false
        statusLabel?.stringValue = turnOn ? "Checking… (allow access if macOS asks)" : ""
        statusLabel?.textColor = .labelColor
        DispatchQueue.global(qos: .utility).async { [ccbarPath] in
            let s = runCLIJSON(ccbarPath, ["live", turnOn ? "on" : "off"]) ?? [:]
            DispatchQueue.main.async {
                self.showLive(s)
                self.onChange()
            }
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
