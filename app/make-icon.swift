// アイコンを描いて 1024px の PNG に書き出す: swift make-icon.swift out.png
import AppKit

let size: CGFloat = 1024
let img = NSImage(size: NSSize(width: size, height: size))
img.lockFocus()
let ctx = NSGraphicsContext.current!.cgContext

// 角丸の下地（macOS のアイコンの余白に合わせて少し内側に）
let inset: CGFloat = 100
let rect = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
let bg = NSBezierPath(roundedRect: rect, xRadius: 185, yRadius: 185)
NSGradient(colors: [NSColor(srgbRed: 0.93, green: 0.48, blue: 0.30, alpha: 1),
                    NSColor(srgbRed: 0.72, green: 0.27, blue: 0.15, alpha: 1)])!
    .draw(in: bg, angle: -90)

// メーターの弧（下地の線と、使った分の線）
let center = CGPoint(x: size / 2, y: size / 2 - 40)
let radius: CGFloat = 250
func arc(_ from: CGFloat, _ to: CGFloat, _ color: NSColor, _ width: CGFloat) {
    let p = NSBezierPath()
    p.appendArc(withCenter: center, radius: radius, startAngle: from, endAngle: to, clockwise: true)
    p.lineWidth = width
    p.lineCapStyle = .round
    color.setStroke()
    p.stroke()
}
arc(200, -20, NSColor(white: 1, alpha: 0.28), 70)
arc(200, 95, NSColor.white, 70)

// 針
let angle = 95 * CGFloat.pi / 180
let tip = CGPoint(x: center.x + cos(angle) * (radius - 70), y: center.y + sin(angle) * (radius - 70))
let needle = NSBezierPath()
needle.move(to: center)
needle.line(to: tip)
needle.lineWidth = 34
needle.lineCapStyle = .round
NSColor.white.setStroke()
needle.stroke()
NSColor.white.setFill()
NSBezierPath(ovalIn: CGRect(x: center.x - 45, y: center.y - 45, width: 90, height: 90)).fill()

// 下の文字
let text = "7d" as NSString
let attrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 150, weight: .heavy),
    .foregroundColor: NSColor.white,
]
let ts = text.size(withAttributes: attrs)
text.draw(at: CGPoint(x: (size - ts.width) / 2, y: 175), withAttributes: attrs)
_ = ctx
img.unlockFocus()

let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
