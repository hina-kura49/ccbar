// CCBar.app: a tiny menu bar app that shows the output of ccbar.
// Every 30 seconds it runs the bundled `ccbar show`; the first line becomes the bar text
// and the lines after `---` become menu items.
// On first launch it registers itself as a login item (can be turned off from the menu)
// and opens the setup guide. Its own text is in English or Japanese (app/Localization.swift).
import AppKit
import ServiceManagement

let refreshSeconds: TimeInterval = 30
let loginAskedKey = "loginItemRegistered"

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
        if takeFirstLaunchGuide(.standard) {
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

    /// Whether Claude Code's sign-in is saved on this Mac (only whether it exists).
    private var loginKeyExists: Bool {
        (runCLIJSON(ccbarPath, ["doctor"])?["login_key"] as? Bool) ?? false
    }

    // Rebuild the menu each time it opens so the toggles are current
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        for line in lines {
            let mi = NSMenuItem(title: line, action: nil, keyEquivalent: "")
            mi.isEnabled = false
            menu.addItem(mi)
        }
        if loadUseMode(.standard) == .cloud && !loginKeyExists {
            let signIn = NSMenuItem(
                title: tr("Sign In to Claude Code Once…", "Claude Code にログインだけしてください…"),
                action: #selector(openSignIn), keyEquivalent: "")
            signIn.target = self
            menu.addItem(signIn)
        }
        menu.addItem(.separator())
        let refreshItem = NSMenuItem(title: tr("Refresh Now", "今すぐ更新"), action: #selector(refreshNow), keyEquivalent: "r")
        refreshItem.target = self
        menu.addItem(refreshItem)
        let liveTitle = tr("Live Usage (All Sessions)", "ライブの使用量（すべてのセッション）")
        let live = NSMenuItem(title: liveTitle, action: #selector(toggleLive), keyEquivalent: "")
        live.target = self
        live.state = liveOn ? .on : .off
        menu.addItem(live)
        let login = NSMenuItem(title: tr("Launch at Login", "ログイン時に起動"), action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        let guideItem = NSMenuItem(title: tr("Setup Guide…", "使い方ガイド…"), action: #selector(openGuide), keyEquivalent: "")
        guideItem.target = self
        menu.addItem(guideItem)
        menu.addItem(.separator())
        let quit = NSMenuItem(
            title: tr("Quit CCBar", "CCBar を終了"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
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
    @objc private func openSignIn() { showGuide(page: .signIn) }

    func showGuide(page: SetupGuide.Page = .welcome) {
        if guide == nil {
            guide = SetupGuide(ccbarPath: ccbarPath) { [weak self] in self?.refresh() }
        }
        guide?.show(page: page)
    }
}

// MARK: - Setup guide

/// A small window that shows a new user around, in plain words: sign in to Claude Code, connect it
/// with one button, and read the menu bar. It checks each step by itself and shows a check mark.
/// It opens by itself only on first launch, and again any time from the menu (Setup Guide…).
final class SetupGuide: NSObject, NSWindowDelegate {
    typealias Page = GuidePage

    /// How this person uses Claude Code (asked on the second page).
    private var mode: UseMode { loadUseMode(.standard) }

    /// The pages of the guide, in order, for that choice (app/Localization.swift).
    private var flow: [Page] { guideFlow(mode) }

    private let ccbarPath: String
    private let onChange: () -> Void
    let window: NSWindow
    private var page: Page = .welcome
    private var poll: Timer?

    private let hero = HeroView()
    private let dots = PageDots()
    private let titleLabel = NSTextField(labelWithString: "")
    private let body = NSStackView()
    private let closeButton = NSButton(title: tr("Close", "閉じる"), target: nil, action: nil)
    private let backButton = NSButton(title: tr("Back", "戻る"), target: nil, action: nil)
    private let nextButton = AccentButton(title: tr("Next", "次へ"), target: nil, action: nil)

    // Widgets updated while a page is open
    private var banner: StatusBanner?
    private var actionButton: NSButton?
    private var undoButton: NSButton?
    private var keepButton: NSButton?
    private var details: NSView?
    private var signedInWhenOpened: Bool?
    private var liveIsOn = false
    private var liveBusy = false
    private var modeButtons: [UseMode: NSButton] = [:]
    private var lastError: String?

    init(ccbarPath: String, onChange: @escaping () -> Void) {
        self.ccbarPath = ccbarPath
        self.onChange = onChange
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 640),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered, defer: false)
        super.init()
        window.title = tr("CCBar Setup", "CCBar の使い方")
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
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
        titleLabel.font = .systemFont(ofSize: 24, weight: .bold)
        body.orientation = .vertical
        body.alignment = .leading
        body.spacing = 12

        closeButton.target = self
        closeButton.action = #selector(close)
        closeButton.keyEquivalent = "\u{1b}"
        backButton.target = self
        backButton.action = #selector(back)
        nextButton.target = self
        nextButton.action = #selector(next)
        nextButton.keyEquivalent = "\r"
        let buttons = NSStackView(views: [closeButton, NSView(), backButton, nextButton])
        buttons.orientation = .horizontal

        let text = NSStackView(views: [titleLabel, body, NSView(), buttons])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 14
        text.edgeInsets = NSEdgeInsets(top: 22, left: 28, bottom: 20, right: 28)

        let content = PaperView()
        for v in [hero, text, dots] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(v)
        }
        NSLayoutConstraint.activate([
            hero.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            hero.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            hero.topAnchor.constraint(equalTo: content.topAnchor),
            hero.heightAnchor.constraint(equalToConstant: 200),
            text.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            text.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            text.topAnchor.constraint(equalTo: hero.bottomAnchor),
            text.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            buttons.widthAnchor.constraint(equalTo: text.widthAnchor, constant: -56),
            body.widthAnchor.constraint(equalTo: text.widthAnchor, constant: -56),
            dots.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            dots.centerYAnchor.constraint(equalTo: buttons.centerYAnchor),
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
        banner = nil
        actionButton = nil
        undoButton = nil
        keepButton = nil
        details = nil
        signedInWhenOpened = nil
        lastError = nil
        liveBusy = false
        modeButtons = [:]
        body.arrangedSubviews.forEach { $0.removeFromSuperview() }

        let index = flow.firstIndex(of: p)
        let n = flow.count
        dots.count = n
        dots.isHidden = index == nil
        if let index {
            dots.current = index
            dots.setAccessibilityLabel(tr("Step \(index + 1) of \(n)", "\(index + 1) / \(n) ページ目"))
        }
        // The live page opened from the menu stands alone; in the cloud flow it is a normal step
        let last = p == .done || index == nil
        closeButton.isHidden = last
        backButton.isHidden = index == nil || index == 0
        nextButton.title = last ? tr("Done", "完了") : tr("Next", "次へ")

        switch p {
        case .welcome:
            hero.art = .icon
            titleLabel.stringValue = tr("Welcome to CCBar", "CCBar へようこそ")
            addText(tr(
                "See how much of Claude Code you have used, any time, in the menu bar.",
                "Claude Code をどれだけ使ったかを、メニューバーでいつでも見られます。"),
                size: 16)
            addText(tr("This guide does four things:", "この案内で、4 つのことをします。"))
            addStep(1, "questionmark.circle", tr("Ask where you use Claude Code", "Claude Code をどこで使うかを聞く"))
            addStep(2, "person.crop.circle.badge.checkmark", tr("Check that you are signed in to Claude Code", "Claude Code にログインできているか確かめる"))
            addStep(3, "link", tr("Connect it to CCBar", "CCBar とつなぐ"))
            addStep(4, "menubar.rectangle", tr("Learn what the menu bar shows", "メニューバーの見方を知る"))
            addText(tr(
                "You can close this guide any time. Reopen it from the menu bar: Setup Guide….",
                "いつでも閉じられます。メニューバーの「使い方ガイド…」から、もう一度開けます。"),
                secondary: true)
        case .choose:
            hero.art = .icon
            titleLabel.stringValue = tr("Where do you use Claude Code?", "Claude Code をどこで使いますか？")
            addModeChoice(.terminal,
                tr("In the Terminal on this Mac", "この Mac のターミナルで使う"),
                tr("Most people. CCBar gets the numbers straight from Claude Code.",
                   "いちばん多い使い方です。Claude Code から、そのまま数字を受け取ります。"))
            addModeChoice(.cloud,
                tr("In the browser (cloud) or on other devices", "ブラウザ（クラウド）やほかの端末で使う"),
                tr("Claude Code on the web, Remote Control, your phone… You open the Terminal only once, to sign in.",
                   "Web 版の Claude Code、Remote Control、スマホなど。ターミナルは、ログインのために一度だけ開きます。"))
            addText(tr(
                "Not sure? Choose the first one. You can change it later from Setup Guide….",
                "迷ったら、上を選んでください。あとで「使い方ガイド…」から変えられます。"),
                secondary: true)
        case .signIn:
            hero.art = .signIn
            titleLabel.stringValue = tr("Sign in to Claude Code", "Claude Code にログイン")
            if mode == .cloud {
                addText(tr(
                    "You open the Terminal only this once, to sign in. After that you don't need to open it again: keep using Claude Code in the browser as usual.",
                    "ターミナルを開くのは、ログインのためのこの一度だけです。そのあとは開かなくてかまいません。Claude Code は、いつもどおりブラウザで使えます。"))
            }
            banner = addBanner(tr("Checking…", "確かめています…"), .waiting)
            addStep(1, "magnifyingglass", tr(
                "Press ⌘ Space, type “Terminal” and press Return.",
                "⌘（コマンド）+ スペースを押し、「ターミナル」と打って Return を押します。"))
            addStep(2, "keyboard", tr(
                "In the window that opens, type claude and press Return.",
                "開いた窓に claude と打って Return を押します。"))
            addStep(3, "safari", tr(
                "Your browser opens. Sign in with your Claude account and allow access.",
                "ブラウザが開きます。Claude のアカウントでログインして、許可します。"))
            addStep(4, "arrow.uturn.backward.circle", tr(
                "Come back here. A check mark appears by itself.",
                "この画面に戻ります。済むと、自動で ✓ が付きます。"))
            let open = NSButton(title: tr("Open Terminal", "ターミナルを開く"), target: self, action: #selector(openTerminal))
            let recheck = NSButton(title: tr("Check Again", "もう一度調べる"), target: self, action: #selector(recheck))
            let install = NSButton(title: tr("How to Install Claude Code", "Claude Code の入れ方"), target: self, action: #selector(openInstallHelp))
            actionButton = install
            install.isHidden = true
            body.addArrangedSubview(NSStackView(views: [open, recheck, install]))
            startPolling(checkSignIn)
        case .connect:
            hero.art = .connect
            titleLabel.stringValue = tr("Connect to CCBar", "CCBar とつなぐ")
            addText(tr(
                "Press the button. CCBar adds itself to Claude Code's settings. It keeps a copy of the old settings, so you can undo it any time.",
                "ボタンを押すと、CCBar が Claude Code の設定に自分を足します。元の設定は控えておくので、いつでも元に戻せます。"))
            let connect = AccentButton(title: tr("Connect Automatically", "自動でつなぐ"), target: self, action: #selector(connectNow))
            actionButton = connect
            let keep = AccentButton(title: tr("Keep It and Connect", "今の表示を残してつなぐ"), target: self, action: #selector(connectKeep))
            keep.isHidden = true
            keepButton = keep
            let undo = NSButton(title: tr("Undo", "元に戻す"), target: self, action: #selector(disconnectNow))
            undo.isHidden = true
            undoButton = undo
            body.addArrangedSubview(NSStackView(views: [connect, keep, undo]))
            banner = addBanner(tr("Checking…", "確かめています…"), .waiting)
            addClaudeOption()
            addDetails()
            startPolling(checkConnection)
        case .menuBar:
            hero.art = .menuBar
            titleLabel.stringValue = tr("Reading the menu bar", "メニューバーの見方")
            addText(tr(
                "Look for “7d” near the clock at the top right of the screen.",
                "画面の右上、時計の近くにある「7d」を見ます。"))
            addStep(1, "chart.bar.fill", tr("7d 41%: you have used 41% of this week's limit.", "7d 41%: 1 週間ぶんの枠の 41% を使いました。"))
            if mode == .cloud {
                addStep(2, "hourglass", tr("7d --: no numbers yet. With live usage on, they arrive within a few minutes.", "7d --: まだ数字が届いていません。ライブの使用量がオンなら、数分で届きます。"))
            } else {
                addStep(2, "hourglass", tr("7d --: no numbers yet. Send a message in Claude Code.", "7d --: まだ数字が届いていません。Claude Code で何か送ってください。"))
            }
            addStep(3, "arrow.up.right", tr("7d ≥41%: not updated for a while, so it may be higher.", "7d ≥41%: しばらく更新がないので、実際はもっと多いかもしれません。"))
            addText(tr(
                "Click it to see when the limit resets and how long until then.",
                "押すと、枠が戻る時刻と、それまでの時間が見られます。"),
                secondary: true)
        case .done:
            hero.art = .done
            titleLabel.stringValue = tr("You're all set", "準備ができました")
            addText(tr(
                "When your weekly limit resets, a notification tells you.",
                "1 週間ぶんの枠が戻ると、通知でお知らせします。"))
            addText(tr(
                "If no notification appears, allow notifications for Script Editor in System Settings → Notifications.",
                "通知が来ないときは、「システム設定 → 通知」で「スクリプトエディタ」を許可してください。"),
                secondary: true)
            addText(tr(
                "You can reopen this guide from the menu: Setup Guide….",
                "この案内は、メニューの「使い方ガイド…」からもう一度見られます。"),
                secondary: true)
        case .live:
            hero.art = .live
            titleLabel.stringValue = mode == .cloud
                ? tr("Turn on live usage", "ライブの使用量をオンにする")
                : tr("Live usage (optional)", "ライブの使用量（任意）")
            addText(mode == .cloud ? tr(
                "Since you use Claude Code in the browser, CCBar asks Anthropic (the company that makes Claude) for your usage every 5 minutes. It needs your OK first.",
                "Claude Code をブラウザで使うので、CCBar が 5 分ごとに Anthropic（Claude を作っている会社）へ使用量を問い合わせます。先に、あなたの同意が要ります。") : tr(
                "Counts what you use outside this Mac's Terminal too, such as Claude Code on the web, right away. CCBar asks Anthropic (the company that makes Claude) for your usage every 5 minutes.",
                "この Mac のターミナル以外（Web 版の Claude Code など）で使った分も、すぐ数えます。CCBar が 5 分ごとに Anthropic（Claude を作っている会社）へ使用量を問い合わせます。"))
            addText(tr(
                "What is sent, and where:\n• To ask, CCBar sends the sign-in key that Claude Code saved on this Mac. It goes only to Anthropic (api.anthropic.com), the same place Claude Code sends it.\n• CCBar doesn't save or change the key, and sends nothing else, anywhere else.\n• It brings back only the usage and the reset time.\n• It may stop working after a Claude Code update. You can turn it off any time from the menu.",
                "何を、どこへ送るか:\n• 問い合わせのために、Claude Code がこの Mac に保存したログインの鍵を送ります。送り先は Anthropic（api.anthropic.com）だけで、Claude Code 自身が送る所と同じです。\n• CCBar は鍵を保存も書き換えもしません。ほかの物を、ほかの所へ送ることもしません。\n• 受け取るのは、使用量と枠が戻る時刻だけです。\n• Claude Code の更新で使えなくなることがあります。メニューからいつでもオフにできます。"),
                secondary: true)
            addText(tr(
                "When you turn it on, your Mac may ask for permission. Click Always Allow.",
                "オンにすると、Mac が許可を求めることがあります。「常に許可」を押してください。"))
            let button = AccentButton(title: tr("Agree and Turn On", "同意してオンにする"), target: self, action: #selector(toggleLive))
            actionButton = button
            body.addArrangedSubview(button)
            banner = addBanner("", .off)
            // Checks again every few seconds, so signing in meanwhile is noticed
            startPolling { [weak self] in self?.refreshLiveStatus() }
        }
    }

    /// One answer to "Where do you use Claude Code?": a radio button with a line under it.
    private func addModeChoice(_ choice: UseMode, _ title: String, _ detail: String) {
        let radio = NSButton(radioButtonWithTitle: title, target: self, action: #selector(chooseMode(_:)))
        radio.font = .systemFont(ofSize: 14, weight: .semibold)
        radio.state = mode == choice ? .on : .off
        modeButtons[choice] = radio
        let note = NSTextField(wrappingLabelWithString: detail)
        note.textColor = .secondaryLabelColor
        note.preferredMaxLayoutWidth = 480
        let box = NSStackView(views: [radio, note])
        box.orientation = .vertical
        box.alignment = .leading
        box.spacing = 4
        box.edgeInsets = NSEdgeInsets(top: 0, left: 0, bottom: 6, right: 0)
        body.addArrangedSubview(box)
    }

    @objc private func chooseMode(_ sender: NSButton) {
        guard let choice = modeButtons.first(where: { $0.value === sender })?.key else { return }
        saveUseMode(choice, .standard)
        for (m, b) in modeButtons { b.state = m == choice ? .on : .off }
        dots.count = flow.count
    }

    @discardableResult
    private func addText(_ s: String, secondary: Bool = false, size: CGFloat? = nil) -> NSTextField {
        let t = NSTextField(wrappingLabelWithString: s)
        if secondary { t.textColor = .secondaryLabelColor }
        if let size { t.font = .systemFont(ofSize: size, weight: .medium) }
        t.preferredMaxLayoutWidth = 504
        body.addArrangedSubview(t)
        return t
    }

    /// A numbered step with a small picture.
    private func addStep(_ n: Int, _ symbol: String, _ s: String) {
        let image = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage())
        image.symbolConfiguration = .init(pointSize: 15, weight: .semibold)
        image.contentTintColor = Look.accent
        image.translatesAutoresizingMaskIntoConstraints = false
        image.widthAnchor.constraint(equalToConstant: 24).isActive = true
        let t = NSTextField(wrappingLabelWithString: s)
        t.preferredMaxLayoutWidth = 430
        let row = NSStackView(views: [StepBadge(n), image, t])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 10
        body.addArrangedSubview(row)
    }

    private func addBanner(_ s: String, _ tone: StatusBanner.Tone) -> StatusBanner {
        let banner = StatusBanner()
        body.addArrangedSubview(banner)
        banner.widthAnchor.constraint(equalTo: body.widthAnchor).isActive = true
        banner.show(s, tone)
        return banner
    }

    /// The other way to connect: hand an instruction file to Claude Code.
    private func addClaudeOption() {
        let t = addText(tr(
            "Or let Claude Code do it: copy the instructions, paste them into Claude Code and say “Do this.”",
            "または Claude Code に任せる: 指示をコピーして Claude Code に貼り、「これをやって」と言うだけです。"),
            secondary: true)
        t.font = .systemFont(ofSize: NSFont.smallSystemFontSize + 1)
        let copy = NSButton(title: tr("Copy Instructions", "指示をコピー"), target: self, action: #selector(copyInstructions))
        let save = NSButton(title: tr("Save as File…", "ファイルに保存…"), target: self, action: #selector(saveInstructions))
        body.addArrangedSubview(NSStackView(views: [copy, save]))
    }

    private var instructionsName: String { lang == .ja ? "SETUP-WITH-CLAUDE.ja" : "SETUP-WITH-CLAUDE" }

    private var instructions: String? {
        Bundle.main.url(forResource: instructionsName, withExtension: "md")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
    }

    @objc private func copyInstructions() {
        guard let text = instructions else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        banner?.show(tr(
            "Copied. Paste it into Claude Code and say “Do this.”",
            "コピーしました。Claude Code に貼って「これをやって」と言ってください。"), .ok)
    }

    @objc private func saveInstructions() {
        guard let text = instructions else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = instructionsName + ".md"
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? text.write(to: url, atomically: true, encoding: .utf8)
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// The exact setting, folded away for developers.
    private func addDetails() {
        let toggle = NSButton(title: detailsTitle(open: false), target: self, action: #selector(toggleDetails(_:)))
        toggle.isBordered = false
        toggle.contentTintColor = Look.accent
        toggle.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)
        let note = NSTextField(wrappingLabelWithString: tr(
            "“Connect Automatically” adds this to ~/.claude/settings.json, after copying the file to settings.json.ccbar-backup. If another status line is set, “Keep It and Connect” runs it after ccbar-cli tap --keep. Undo removes it again.",
            "「自動でつなぐ」は、~/.claude/settings.json を settings.json.ccbar-backup に控えてから、次を足します。別の status line があるときの「今の表示を残してつなぐ」は、ccbar-cli tap --keep のあとに元のコマンドを動かします。「元に戻す」で消えます。"))
        note.textColor = .secondaryLabelColor
        note.font = .systemFont(ofSize: 11)
        note.preferredMaxLayoutWidth = 504
        let code = CodeBox(snippet)
        let box = NSStackView(views: [note, code])
        box.orientation = .vertical
        box.alignment = .leading
        box.isHidden = true
        details = box
        let row = NSStackView(views: [toggle, NSView()])
        body.addArrangedSubview(row)
        body.addArrangedSubview(box)
        box.widthAnchor.constraint(equalTo: body.widthAnchor).isActive = true
        code.widthAnchor.constraint(equalTo: box.widthAnchor).isActive = true
    }

    private func detailsTitle(open: Bool) -> String {
        (open ? "▾ " : "▸ ") + tr("Details (for developers)", "くわしく見る（開発者向け）")
    }

    @objc private func toggleDetails(_ sender: NSButton) {
        guard let details else { return }
        details.isHidden.toggle()
        sender.title = detailsTitle(open: !details.isHidden)
    }

    @objc private func close() { window.close() }

    @objc private func back() {
        if let i = flow.firstIndex(of: page), i > 0 { render(flow[i - 1]) }
    }

    @objc private func next() {
        if let i = flow.firstIndex(of: page), i + 1 < flow.count {
            render(flow[i + 1])
        } else {
            window.close()
        }
    }

    // MARK: Checks

    private func startPolling(_ check: @escaping () -> Void) {
        check()
        poll = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in check() }
    }

    private func doctor(_ then: @escaping ([String: Any]) -> Void) {
        DispatchQueue.global(qos: .utility).async { [ccbarPath] in
            let d = runCLIJSON(ccbarPath, ["doctor"]) ?? [:]
            DispatchQueue.main.async { then(d) }
        }
    }

    @objc private func recheck() {
        banner?.show(tr("Checking…", "確かめています…"), .waiting)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            if self?.page == .signIn { self?.checkSignIn() }
        }
    }

    /// Tell apart: not installed, installed but not signed in, signed in.
    private func checkSignIn() {
        doctor { d in
            guard self.page == .signIn, let banner = self.banner else { return }
            let installed = d["claude_installed"] as? Bool ?? false
            let signedIn = signInDone(
                self.mode,
                accountSignedIn: d["claude_signed_in"] as? Bool ?? false,
                loginKey: d["login_key"] as? Bool ?? false)
            self.actionButton?.isHidden = installed
            if self.signedInWhenOpened == nil { self.signedInWhenOpened = signedIn }
            if signedIn {
                banner.show(tr("You're signed in to Claude Code.", "Claude Code にログインできています。"), .ok)
                // Signed in while this page was open: move on by itself
                if self.signedInWhenOpened == false {
                    self.signedInWhenOpened = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        if self.page == .signIn { self.next() }
                    }
                }
            } else if installed && self.mode == .cloud {
                banner.show(tr(
                    "Claude Code is installed. Just sign in, with the steps below.",
                    "Claude Code は入っています。下の手順で、ログインだけしてください。"), .waiting)
            } else if installed {
                banner.show(tr(
                    "Claude Code is installed. Sign in with the steps below.",
                    "Claude Code は入っています。あとは下の手順でログインするだけです。"), .waiting)
            } else {
                banner.show(tr(
                    "Claude Code doesn't seem to be installed yet. Install it first, then sign in.",
                    "Claude Code がまだ入っていないようです。先に入れてから、ログインします。"), .warning)
            }
        }
    }

    private func checkConnection() {
        doctor { d in
            guard self.page == .connect, let banner = self.banner else { return }
            let configured = d["statusline_configured"] as? Bool ?? false
            let other = d["statusline_other"] as? Bool ?? false
            let signedIn = d["claude_signed_in"] as? Bool ?? false
            let tapped = (d["tapped_at"] as? NSNumber)?.intValue ?? 0
            self.actionButton?.isHidden = configured || other
            self.keepButton?.isHidden = configured || !other
            self.undoButton?.isHidden = !configured
            if let error = self.lastError {
                banner.show(error, .warning)
            } else if configured && tapped > 0 {
                banner.show(tr(
                    "Connected. The numbers have arrived. Look at the menu bar.",
                    "つながりました。数字が届いています。メニューバーを見てください。"), .ok)
                self.onChange()
            } else if configured && !signedIn {
                banner.show(tr(
                    "Connected, but you don't seem to be signed in to Claude Code. Go back one page and sign in.",
                    "つながっています。ただ、Claude Code にまだログインしていないようです。前のページに戻って、ログインしてください。"), .warning)
            } else if configured {
                banner.show(tr(
                    "Connected. Send any message in Claude Code, and the numbers arrive.",
                    "つながりました。Claude Code で何か 1 つ送ると、数字が届きます。"), .waiting)
            } else if other {
                banner.show(tr(
                    "Claude Code already shows something else at the bottom of its screen. You can keep it and still connect.",
                    "Claude Code の画面の下に、別のものを出す設定がすでにあります。それを残したまま、つなげます。"), .warning)
            } else {
                banner.show(tr("Not connected yet.", "まだつながっていません。"), .off)
            }
        }
    }

    @objc private func connectNow() { runConnect(["connect"]) }
    @objc private func connectKeep() { runConnect(["connect", "--keep"]) }
    @objc private func disconnectNow() { runConnect(["disconnect"]) }

    /// Run `ccbar connect` / `disconnect` and show what happened.
    func runConnect(_ args: [String]) {
        DispatchQueue.global(qos: .utility).async { [ccbarPath] in
            let r = runCLIJSON(ccbarPath, args) ?? ["ok": false, "error": "write-failed"]
            DispatchQueue.main.async {
                switch r["error"] as? String {
                case nil: self.lastError = nil
                case "invalid"?:
                    self.lastError = tr(
                        "Claude Code's settings file has a mistake in it, so CCBar left it untouched. See the details below.",
                        "Claude Code の設定ファイルに書き間違いがあるので、CCBar は触らずに止めました。くわしくは下の説明を見てください。")
                case "other"?: self.lastError = nil
                default:
                    self.lastError = tr(
                        "CCBar couldn't change Claude Code's settings. Nothing was changed.",
                        "Claude Code の設定を書きかえられませんでした。何も変えていません。")
                }
                self.checkConnection()
                self.onChange()
            }
        }
    }

    @objc private func openTerminal() {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"))
    }

    @objc private func openInstallHelp() {
        let page = lang == .ja ? "guide.ja.html#claude" : "guide.html#claude"
        if let url = URL(string: "https://hina-kura49.github.io/ccbar/\(page)") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: Live

    private func refreshLiveStatus() {
        guard !liveBusy else { return }
        DispatchQueue.global(qos: .utility).async { [ccbarPath] in
            var s = runCLIJSON(ccbarPath, ["live", "status"]) ?? [:]
            s["login_key"] = runCLIJSON(ccbarPath, ["doctor"])?["login_key"] as? Bool ?? false
            DispatchQueue.main.async { if !self.liveBusy { self.showLive(s) } }
        }
    }

    private func showLive(_ s: [String: Any]) {
        guard page == .live, let banner, let button = actionButton else { return }
        let on = s["live"] as? Bool ?? false
        // No saved sign-in on this Mac (people who use only the cloud): sign in once first
        if !on, s["login_key"] as? Bool == false {
            liveIsOn = false
            button.title = tr("Agree and Turn On", "同意してオンにする")
            button.isEnabled = false
            banner.show(mode == .cloud ? tr(
                "Claude Code isn't signed in on this Mac yet. Just sign in once (go back one page), then come back here.",
                "この Mac では、まだ Claude Code にログインしていません。ログインだけしてください（前のページの手順）。済んだら、ここに戻ります。") : tr(
                "Claude Code isn't signed in on this Mac yet. Just sign in once (Setup Guide…), then come back here.",
                "この Mac では、まだ Claude Code にログインしていません。ログインだけしてください（「使い方ガイド…」の手順）。済んだら、ここに戻ります。"), .warning)
            return
        }
        liveIsOn = on
        button.title = on
            ? tr("Turn Off Live Usage", "ライブの使用量をオフにする")
            : tr("Agree and Turn On", "同意してオンにする")
        button.isEnabled = true
        guard on else {
            banner.show(tr("Live usage is off.", "ライブの使用量はオフです。"), .off)
            return
        }
        switch s["error"] as? String {
        case nil:
            banner.show(tr("Live usage is on.", "ライブの使用量はオンです。"), .ok)
        case "expired"?:
            banner.show(tr(
                "Claude Code's sign-in has expired. Open Claude Code once; CCBar tries again every 5 minutes.",
                "Claude Code のログインの期限が切れています。Claude Code を一度開いてください。CCBar は 5 分ごとに試し直します。"), .warning)
        case "no-credentials"?:
            banner.show(tr(
                "Couldn't use Claude Code's sign-in. Just sign in to Claude Code once, or click Always Allow when your Mac asks.",
                "Claude Code のログインを使えませんでした。Claude Code にログインだけするか、Mac に聞かれたら「常に許可」を押してください。"), .warning)
        default:
            banner.show(tr(
                "Couldn't reach Claude. CCBar tries again every 5 minutes.",
                "Claude につながりませんでした。CCBar は 5 分ごとに試し直します。"), .warning)
        }
    }

    @objc private func toggleLive() {
        guard let button = actionButton else { return }
        let turnOn = !liveIsOn
        button.isEnabled = false
        liveBusy = true
        banner?.show(turnOn ? tr("Checking… (click Allow if your Mac asks)", "確かめています…（Mac に聞かれたら「許可」を押してください）") : "", .waiting)
        DispatchQueue.global(qos: .utility).async { [ccbarPath] in
            let s = runCLIJSON(ccbarPath, ["live", turnOn ? "on" : "off"]) ?? [:]
            DispatchQueue.main.async {
                self.liveBusy = false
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
