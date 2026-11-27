// CCBar.app: a tiny menu bar app that shows the output of ccbar.
// Every 30 seconds it runs the bundled `ccbar show`; the first line becomes the bar text
// and the lines after `---` become menu items.
// On first launch it registers itself as a login item (can be turned off from the menu).
import AppKit
import ServiceManagement

let refreshSeconds: TimeInterval = 30
let loginAskedKey = "loginItemRegistered"

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var timer: Timer?
    private var lines: [String] = []
    private let ccbarPath: String = {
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
    }

    private func registerLoginItemOnce() {
        guard !UserDefaults.standard.bool(forKey: loginAskedKey) else { return }
        try? SMAppService.mainApp.register()
        UserDefaults.standard.set(true, forKey: loginAskedKey)
    }

    private func refresh() {
        DispatchQueue.global(qos: .utility).async { [ccbarPath] in
            let out = Self.run(ccbarPath, ["show"])
            DispatchQueue.main.async { self.apply(out) }
        }
    }

    private static func run(_ path: String, _ args: [String]) -> String? {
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

    // Rebuild the menu each time it opens so the login item state is current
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
        let login = NSMenuItem(title: "Launch at Login", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit CCBar", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    @objc private func refreshNow() { refresh() }

    @objc private func toggleLogin() {
        let svc = SMAppService.mainApp
        if svc.status == .enabled {
            try? svc.unregister()
        } else {
            try? svc.register()
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
