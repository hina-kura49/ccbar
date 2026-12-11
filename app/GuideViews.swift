// The look of the setup guide: ccbar's orange (the app icon's gradient), a picture for each page,
// page dots, a box for the setting and a status banner. Every color adapts to dark mode.
import AppKit

extension NSAppearance {
    var isDark: Bool { bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
}

enum Look {
    /// The app icon's gradient (app/make-icon.swift).
    static let iconTop = NSColor(srgbRed: 0.93, green: 0.48, blue: 0.30, alpha: 1)
    static let iconBottom = NSColor(srgbRed: 0.72, green: 0.27, blue: 0.15, alpha: 1)

    static func dynamic(_ light: NSColor, _ dark: NSColor) -> NSColor {
        NSColor(name: nil) { $0.isDark ? dark : light }
    }

    static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: r, green: g, blue: b, alpha: a)
    }

    /// Buttons, the current page dot and highlights.
    static let accent = dynamic(rgb(0.91, 0.38, 0.16), rgb(1.0, 0.48, 0.24))
    /// The soft orange background under the text, like the DMG window.
    static let paperTop = dynamic(rgb(0.99, 0.91, 0.85), rgb(0.20, 0.13, 0.10))
    static let paperBottom = dynamic(rgb(1.0, 0.97, 0.95), rgb(0.13, 0.11, 0.10))
    static let codeFill = dynamic(rgb(1.0, 1.0, 1.0, 0.75), rgb(0.0, 0.0, 0.0, 0.35))
    static let codeStroke = dynamic(rgb(0.91, 0.38, 0.16, 0.35), rgb(1.0, 0.48, 0.24, 0.45))
    static let codeText = dynamic(rgb(0.45, 0.17, 0.07), rgb(1.0, 0.80, 0.68))
    static let dotOff = dynamic(rgb(0.91, 0.38, 0.16, 0.25), rgb(1.0, 0.48, 0.24, 0.3))
}

/// A view that draws itself and redraws when the appearance (light or dark) changes.
class LookView: NSView {
    override var isFlipped: Bool { true }
    override func viewDidChangeEffectiveAppearance() { needsDisplay = true }
}

/// The window background: a soft orange gradient.
final class PaperView: LookView {
    override func draw(_ dirtyRect: NSRect) {
        NSGradient(starting: Look.paperTop, ending: Look.paperBottom)?.draw(in: bounds, angle: 90)
    }
}

/// The colored band at the top of each page, with a picture for the page.
final class HeroView: LookView {
    enum Art { case icon, signIn, connect, menuBar, live, done }

    var art: Art = .icon { didSet { needsDisplay = true } }
    var icon: NSImage = NSApp.applicationIconImage

    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.isDark
        let top = dark ? Look.iconTop.blended(withFraction: 0.25, of: .black)! : Look.iconTop
        let bottom = dark ? Look.iconBottom.blended(withFraction: 0.25, of: .black)! : Look.iconBottom
        NSGradient(starting: top, ending: bottom)?.draw(in: bounds, angle: -70)
        // A soft glow behind the picture
        let glow = NSGradient(starting: NSColor(white: 1, alpha: 0.28), ending: NSColor(white: 1, alpha: 0))
        glow?.draw(fromCenter: center, radius: 0, toCenter: center, radius: 150, options: [])

        switch art {
        case .icon: drawIcon(at: center, size: 104, shadow: true)
        case .signIn: drawSignIn()
        case .connect: drawConnect()
        case .menuBar: drawMenuBar()
        case .live: drawLive()
        case .done: drawDone()
        }
    }

    /// The middle of the band below the title bar.
    private var center: NSPoint { NSPoint(x: bounds.midX, y: (bounds.height + 28) / 2) }

    private func drawIcon(at c: NSPoint, size: CGFloat, shadow: Bool) {
        NSGraphicsContext.saveGraphicsState()
        if shadow {
            let s = NSShadow()
            s.shadowColor = NSColor(white: 0, alpha: 0.3)
            s.shadowOffset = NSSize(width: 0, height: -6)
            s.shadowBlurRadius = 14
            s.set()
        }
        icon.draw(in: NSRect(x: c.x - size / 2, y: c.y - size / 2, width: size, height: size),
                  from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        NSGraphicsContext.restoreGraphicsState()
    }

    private func symbol(_ name: String, _ size: CGFloat, _ colors: [NSColor]) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: size, weight: .semibold)
            .applying(.init(paletteColors: colors))
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config)
    }

    private func drawSymbol(_ name: String, at c: NSPoint, size: CGFloat, color: NSColor = .white) {
        drawSymbol(name, at: c, size: size, colors: [color])
    }

    /// `colors` paints the symbol's layers in order, such as the check mark and then its circle.
    private func drawSymbol(_ name: String, at c: NSPoint, size: CGFloat, colors: [NSColor]) {
        guard let img = symbol(name, size, colors) else { return }
        let s = img.size
        img.draw(in: NSRect(x: c.x - s.width / 2, y: c.y - s.height / 2, width: s.width, height: s.height),
                 from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    private func text(_ s: String, _ size: CGFloat, _ color: NSColor, weight: NSFont.Weight = .semibold,
                      mono: Bool = false) -> NSAttributedString {
        let font = mono
            ? NSFont.monospacedSystemFont(ofSize: size, weight: weight)
            : NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
        return NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color])
    }

    private func dottedArrow(from a: NSPoint, to b: NSPoint) {
        let path = NSBezierPath()
        path.move(to: a)
        path.line(to: b)
        path.lineWidth = 4
        path.lineCapStyle = .round
        path.setLineDash([0.1, 10], count: 2, phase: 0)
        NSColor(white: 1, alpha: 0.9).setStroke()
        path.stroke()
        drawSymbol("chevron.right", at: NSPoint(x: b.x + 6, y: b.y), size: 18)
    }

    private func drawTerminal(_ term: NSRect, line: String) {
        NSGraphicsContext.saveGraphicsState()
        let s = NSShadow()
        s.shadowColor = NSColor(white: 0, alpha: 0.3)
        s.shadowOffset = NSSize(width: 0, height: -5)
        s.shadowBlurRadius = 12
        s.set()
        NSColor(srgbRed: 0.11, green: 0.11, blue: 0.12, alpha: 1).setFill()
        NSBezierPath(roundedRect: term, xRadius: 14, yRadius: 14).fill()
        NSGraphicsContext.restoreGraphicsState()
        for (i, color) in [NSColor.systemRed, .systemYellow, .systemGreen].enumerated() {
            color.setFill()
            NSBezierPath(ovalIn: NSRect(x: term.minX + 12 + CGFloat(i) * 12, y: term.minY + 10, width: 8, height: 8)).fill()
        }
        text(line, 17, .white, weight: .bold, mono: true).draw(at: NSPoint(x: term.minX + 14, y: term.minY + 34))
    }

    /// Type `claude` in Terminal, then sign in in the browser.
    private func drawSignIn() {
        let c = center
        drawTerminal(NSRect(x: c.x - 170, y: c.y - 42, width: 150, height: 84), line: "› claude")
        dottedArrow(from: NSPoint(x: c.x - 4, y: c.y), to: NSPoint(x: c.x + 50, y: c.y))
        let p = NSPoint(x: c.x + 118, y: c.y)
        NSColor(white: 1, alpha: 0.95).setFill()
        NSBezierPath(ovalIn: NSRect(x: p.x - 44, y: p.y - 44, width: 88, height: 88)).fill()
        drawSymbol("person.fill", at: p, size: 40, color: Look.iconBottom)
        let badge = NSPoint(x: p.x + 32, y: p.y + 30)
        NSColor.white.setFill()
        NSBezierPath(ovalIn: NSRect(x: badge.x - 15, y: badge.y - 15, width: 30, height: 30)).fill()
        drawSymbol("checkmark.circle.fill", at: badge, size: 24, colors: [.white, .systemGreen])
    }

    /// Claude Code in a terminal sends its usage to CCBar.
    private func drawConnect() {
        let c = center
        let term = NSRect(x: c.x - 150, y: c.y - 36, width: 92, height: 72)
        NSGraphicsContext.saveGraphicsState()
        let s = NSShadow()
        s.shadowColor = NSColor(white: 0, alpha: 0.3)
        s.shadowOffset = NSSize(width: 0, height: -5)
        s.shadowBlurRadius = 12
        s.set()
        NSColor(srgbRed: 0.11, green: 0.11, blue: 0.12, alpha: 1).setFill()
        NSBezierPath(roundedRect: term, xRadius: 14, yRadius: 14).fill()
        NSGraphicsContext.restoreGraphicsState()
        for (i, color) in [NSColor.systemRed, .systemYellow, .systemGreen].enumerated() {
            color.setFill()
            NSBezierPath(ovalIn: NSRect(x: term.minX + 10 + CGFloat(i) * 11, y: term.minY + 9, width: 7, height: 7)).fill()
        }
        text("›_", 22, .white, weight: .bold, mono: true).draw(at: NSPoint(x: term.minX + 14, y: term.minY + 26))
        text("7d 41%", 10, NSColor(white: 1, alpha: 0.7), mono: true).draw(at: NSPoint(x: term.minX + 44, y: term.minY + 52))
        dottedArrow(from: NSPoint(x: c.x - 44, y: c.y), to: NSPoint(x: c.x + 38, y: c.y))
        drawIcon(at: NSPoint(x: c.x + 106, y: c.y), size: 84, shadow: true)
    }

    /// The menu bar with "7d 41%" and its menu open.
    private func drawMenuBar() {
        let c = center
        let bar = NSRect(x: c.x - 190, y: c.y - 46, width: 380, height: 30)
        NSColor(white: 1, alpha: 0.92).setFill()
        NSBezierPath(roundedRect: bar, xRadius: 9, yRadius: 9).fill()
        // Other menu bar items, as gray blocks
        NSColor(white: 0, alpha: 0.12).setFill()
        for x in [bar.minX + 14, bar.minX + 46, bar.minX + 78] {
            NSBezierPath(roundedRect: NSRect(x: x, y: bar.midY - 4, width: 24, height: 8), xRadius: 4, yRadius: 4).fill()
        }
        let pill = NSRect(x: bar.maxX - 158, y: bar.minY + 4, width: 78, height: 22)
        Look.iconBottom.setFill()
        NSBezierPath(roundedRect: pill, xRadius: 6, yRadius: 6).fill()
        let label = text("7d 41%", 13, .white)
        label.draw(at: NSPoint(x: pill.midX - label.size().width / 2, y: pill.midY - label.size().height / 2))
        let clock = text("9:41", 13, NSColor(white: 0.1, alpha: 1))
        clock.draw(at: NSPoint(x: bar.maxX - 14 - clock.size().width, y: bar.midY - clock.size().height / 2))
        // The open menu
        let menu = NSRect(x: pill.minX - 4, y: bar.maxY + 6, width: 196, height: 62)
        NSGraphicsContext.saveGraphicsState()
        let s = NSShadow()
        s.shadowColor = NSColor(white: 0, alpha: 0.25)
        s.shadowOffset = NSSize(width: 0, height: -4)
        s.shadowBlurRadius = 10
        s.set()
        NSColor(white: 1, alpha: 0.97).setFill()
        NSBezierPath(roundedRect: menu, xRadius: 9, yRadius: 9).fill()
        NSGraphicsContext.restoreGraphicsState()
        text("7-day  41%  resets Sat 09:00", 10, NSColor(white: 0.45, alpha: 1), weight: .regular)
            .draw(at: NSPoint(x: menu.minX + 10, y: menu.minY + 8))
        NSColor(white: 0, alpha: 0.12).setFill()
        for (i, w) in [CGFloat(110), 140].enumerated() {
            NSBezierPath(roundedRect: NSRect(x: menu.minX + 10, y: menu.minY + 30 + CGFloat(i) * 14, width: w, height: 7),
                         xRadius: 3.5, yRadius: 3.5).fill()
        }
    }

    /// Terminal, cloud and Remote Control sessions all count.
    private func drawLive() {
        let c = center
        let names = ["terminal.fill", "cloud.fill", "iphone"]
        for (i, name) in names.enumerated() {
            let y = c.y + CGFloat(i - 1) * 40
            let p = NSPoint(x: c.x - 120, y: y)
            NSColor(white: 1, alpha: 0.22).setFill()
            NSBezierPath(ovalIn: NSRect(x: p.x - 18, y: p.y - 18, width: 36, height: 36)).fill()
            drawSymbol(name, at: p, size: 17)
            let line = NSBezierPath()
            line.move(to: NSPoint(x: p.x + 24, y: p.y))
            line.curve(to: NSPoint(x: c.x + 42, y: c.y), controlPoint1: NSPoint(x: c.x - 20, y: p.y),
                       controlPoint2: NSPoint(x: c.x, y: c.y))
            line.lineWidth = 3
            line.lineCapStyle = .round
            line.setLineDash([0.1, 8], count: 2, phase: 0)
            NSColor(white: 1, alpha: 0.85).setStroke()
            line.stroke()
        }
        drawIcon(at: NSPoint(x: c.x + 96, y: c.y), size: 84, shadow: true)
    }

    /// All set: the icon with a check mark, and the reset notification bell.
    private func drawDone() {
        let c = center
        drawIcon(at: c, size: 96, shadow: true)
        let badge = NSPoint(x: c.x + 40, y: c.y + 36)
        NSColor.white.setFill()
        NSBezierPath(ovalIn: NSRect(x: badge.x - 17, y: badge.y - 17, width: 34, height: 34)).fill()
        drawSymbol("checkmark.circle.fill", at: badge, size: 28, colors: [.white, .systemGreen])
        drawSymbol("bell.badge.fill", at: NSPoint(x: c.x - 110, y: c.y - 6), size: 34)
        drawSymbol("sparkles", at: NSPoint(x: c.x + 112, y: c.y - 18), size: 26)
    }
}

/// Where you are in the guide: one dot per page, the current one a longer orange pill.
final class PageDots: LookView {
    var count = 1 { didSet { needsDisplay = true; invalidateIntrinsicContentSize() } }
    var current = 0 { didSet { needsDisplay = true } }
    private let dot: CGFloat = 8, gap: CGFloat = 7, wide: CGFloat = 22

    override var intrinsicContentSize: NSSize {
        NSSize(width: CGFloat(count - 1) * (dot + gap) + wide, height: dot)
    }

    override func draw(_ dirtyRect: NSRect) {
        var x: CGFloat = 0
        for i in 0..<count {
            let w = i == current ? wide : dot
            (i == current ? Look.accent : Look.dotOff).setFill()
            NSBezierPath(roundedRect: NSRect(x: x, y: 0, width: w, height: dot), xRadius: dot / 2, yRadius: dot / 2).fill()
            x += w + gap
        }
    }
}

/// A rounded, tinted box around the setting to copy.
final class CodeBox: LookView {
    let label: NSTextField

    init(_ code: String) {
        label = NSTextField(wrappingLabelWithString: code)
        super.init(frame: .zero)
        label.font = .monospacedSystemFont(ofSize: 12, weight: .medium)
        label.textColor = Look.codeText
        label.isSelectable = true
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
        ])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 12, yRadius: 12)
        Look.codeFill.setFill()
        path.fill()
        Look.codeStroke.setStroke()
        path.lineWidth = 1
        path.stroke()
    }
}

/// A one-line status with an icon on a tinted band, such as "Connected".
final class StatusBanner: LookView {
    enum Tone {
        case ok, waiting, warning, off

        var color: NSColor {
            switch self {
            case .ok: .systemGreen
            case .waiting: Look.accent
            case .warning: .systemOrange
            case .off: .secondaryLabelColor
            }
        }

        var symbol: String {
            switch self {
            case .ok: "checkmark.circle.fill"
            case .waiting: "hourglass"
            case .warning: "exclamationmark.triangle.fill"
            case .off: "circle.dashed"
            }
        }
    }

    private let image = NSImageView()
    private let label = NSTextField(wrappingLabelWithString: "")
    private var tone: Tone = .off

    init() {
        super.init(frame: .zero)
        label.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        label.preferredMaxLayoutWidth = 440
        for v in [image, label] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
        }
        image.setContentHuggingPriority(.required, for: .horizontal)
        NSLayoutConstraint.activate([
            image.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            image.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 8),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 9),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -9),
        ])
        isHidden = true
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ text: String, _ tone: Tone) {
        self.tone = tone
        isHidden = text.isEmpty
        label.stringValue = text
        label.textColor = tone == .off ? .secondaryLabelColor : .labelColor
        image.image = NSImage(systemSymbolName: tone.symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 15, weight: .semibold))
        image.contentTintColor = tone.color
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        tone.color.withAlphaComponent(0.14).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10).fill()
    }
}

/// A numbered circle for a step.
final class StepBadge: LookView {
    private let number: String

    init(_ n: Int) {
        number = String(n)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 24), heightAnchor.constraint(equalToConstant: 24),
        ])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ dirtyRect: NSRect) {
        Look.accent.setFill()
        NSBezierPath(ovalIn: bounds).fill()
        let t = NSAttributedString(string: number, attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .bold), .foregroundColor: NSColor.white,
        ])
        t.draw(at: NSPoint(x: bounds.midX - t.size().width / 2, y: bounds.midY - t.size().height / 2))
    }
}

/// A filled orange button for the main action on a page. It stays orange even when the window
/// is in the background, unlike a tinted system button.
final class AccentButton: NSButton {
    init(title: String, target: AnyObject?, action: Selector?) {
        super.init(frame: .zero)
        self.title = title
        self.target = target
        self.action = action
        isBordered = false
        wantsLayer = true
        layer?.cornerRadius = 8
        font = .systemFont(ofSize: NSFont.systemFontSize + 1, weight: .semibold)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var title: String {
        didSet { updateTitle() }
    }

    override var isEnabled: Bool {
        didSet { needsDisplay = true }
    }

    private func updateTitle() {
        attributedTitle = NSAttributedString(string: title, attributes: [
            .font: font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .semibold),
            .foregroundColor: NSColor.white,
        ])
        invalidateIntrinsicContentSize()
    }

    override var intrinsicContentSize: NSSize {
        let s = attributedTitle.size()
        return NSSize(width: ceil(s.width) + 32, height: max(30, ceil(s.height) + 12))
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        let color = isHighlighted ? Look.iconBottom : Look.accent
        effectiveAppearance.performAsCurrentDrawingAppearance {
            self.layer?.backgroundColor = color.withAlphaComponent(self.isEnabled ? 1 : 0.5).cgColor
        }
    }

    override func viewDidChangeEffectiveAppearance() { needsDisplay = true }
}
