import AppKit
import AVFoundation
import ImageIO
import UniformTypeIdentifiers
import CoreImage

// Renders the short silent demo video used in the README.
// Usage: make-demo-video <project-root>
let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")

let W: CGFloat = 1280
let H: CGFloat = 720
let FPS: Double = 30
let DURATION: Double = 17.6
let TOTAL_FRAMES = Int(DURATION * FPS)

func col(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255,
            green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255,
            alpha: a)
}

let cream = col(0xD9C89D)
let creamBright = col(0xF0E4C4)
let textMain = col(0xE8EEE9)
let textDim = col(0x8B9B96)
let green = col(0x72D18D)

func clamp01(_ x: Double) -> CGFloat { CGFloat(max(0, min(1, x))) }
func easeOut(_ x: Double) -> CGFloat { let t = clamp01(x); return 1 - pow(1 - t, 3) }
func appear(_ t: Double, _ start: Double, _ dur: Double = 0.55) -> CGFloat { easeOut((t - start) / dur) }

func rounded(_ rect: CGRect, _ radius: CGFloat, fill: NSColor? = nil, stroke: NSColor? = nil, line: CGFloat = 1) {
    let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    if let fill { fill.setFill(); path.fill() }
    if let stroke { stroke.setStroke(); path.lineWidth = line; path.stroke() }
}

func textWidth(_ s: String, size: CGFloat, weight: NSFont.Weight = .semibold) -> CGFloat {
    let attr = NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight)])
    return attr.size().width
}

func drawText(_ s: String, _ rect: CGRect, size: CGFloat, weight: NSFont.Weight = .semibold,
              color: NSColor = textMain, align: NSTextAlignment = .left, alpha: CGFloat = 1,
              mono: Bool = false, lineSpacing: CGFloat = 4) {
    guard alpha > 0.001 else { return }
    let font = mono ? NSFont.monospacedSystemFont(ofSize: size, weight: weight) : NSFont.systemFont(ofSize: size, weight: weight)
    let para = NSMutableParagraphStyle()
    para.alignment = align
    para.lineSpacing = lineSpacing
    let attr = NSAttributedString(string: s, attributes: [
        .font: font,
        .foregroundColor: color.withAlphaComponent(color.alphaComponent * alpha),
        .paragraphStyle: para
    ])
    let bounding = attr.boundingRect(with: CGSize(width: rect.width, height: .greatestFiniteMagnitude),
                                     options: [.usesLineFragmentOrigin, .usesFontLeading])
    let y = rect.minY + max(0, (rect.height - bounding.height) / 2)
    attr.draw(with: CGRect(x: rect.minX, y: y, width: rect.width, height: min(rect.height, bounding.height + 2)),
              options: [.usesLineFragmentOrigin, .usesFontLeading])
}

func drawImage(_ image: NSImage, in rect: CGRect, alpha: CGFloat = 1, corner: CGFloat = 0, shadow: Bool = false) {
    guard alpha > 0.001 else { return }
    NSGraphicsContext.saveGraphicsState()
    if shadow {
        let sh = NSShadow()
        sh.shadowColor = NSColor.black.withAlphaComponent(0.45)
        sh.shadowBlurRadius = 30
        sh.shadowOffset = CGSize(width: 0, height: -12)
        sh.set()
    }
    if corner > 0 {
        NSBezierPath(roundedRect: rect, xRadius: corner, yRadius: corner).addClip()
    }
    image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: alpha, respectFlipped: true, hints: nil)
    NSGraphicsContext.restoreGraphicsState()
}

func drawLogo(center: CGPoint, radius: CGFloat, alpha: CGFloat = 1) {
    guard alpha > 0.001 else { return }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current?.cgContext.setAlpha(alpha)
    let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
    let sh = NSShadow()
    sh.shadowColor = NSColor.black.withAlphaComponent(0.35)
    sh.shadowBlurRadius = radius * 0.5
    sh.shadowOffset = CGSize(width: 0, height: radius * 0.1)
    sh.set()
    let path = NSBezierPath(ovalIn: rect)
    if let grad = NSGradient(colors: [col(0xF3E7C9), col(0xD5C49B), col(0x8F8060)]) {
        grad.draw(in: path, relativeCenterPosition: NSPoint(x: -0.3, y: -0.3))
    }
    NSGraphicsContext.restoreGraphicsState()
    let inner = radius * 0.34
    col(0x10191B, alpha).setFill()
    let innerRect = CGRect(x: center.x - inner, y: center.y - inner, width: inner * 2, height: inner * 2)
    NSBezierPath(ovalIn: innerRect).fill()
}

let appIcon = NSImage(contentsOf: root.appendingPathComponent("mac-icon/AppIcon-1024.png"))

func drawAppIcon(center: CGPoint, contentSize: CGFloat, alpha: CGFloat = 1) {
    guard alpha > 0.001, let appIcon else { return }
    // The 1024 canvas keeps the standard macOS padding; scale so the visible
    // icon body matches contentSize.
    let full = contentSize * 1024.0 / 824.0
    let rect = CGRect(x: center.x - full / 2, y: center.y - full / 2, width: full, height: full)
    drawImage(appIcon, in: rect, alpha: alpha)
}

func drawFeatureIcon(_ kind: String, center: CGPoint, alpha: CGFloat) {
    guard alpha > 0.001 else { return }
    switch kind {
    case "trackpad":
        let r = CGRect(x: center.x - 33, y: center.y - 22, width: 66, height: 44)
        rounded(r, 10, fill: col(0xFFFFFF, 0.06 * alpha), stroke: cream.withAlphaComponent(0.85 * alpha), line: 2)
        let pointer = NSBezierPath()
        pointer.move(to: CGPoint(x: center.x - 4, y: center.y - 8))
        pointer.line(to: CGPoint(x: center.x - 4, y: center.y + 10))
        pointer.line(to: CGPoint(x: center.x + 2, y: center.y + 4))
        pointer.line(to: CGPoint(x: center.x + 7, y: center.y + 13))
        pointer.line(to: CGPoint(x: center.x + 11, y: center.y + 11))
        pointer.line(to: CGPoint(x: center.x + 6, y: center.y + 2))
        pointer.line(to: CGPoint(x: center.x + 13, y: center.y + 2))
        pointer.close()
        cream.setFill()
        pointer.fill()
    case "voice":
        drawAppIcon(center: center, contentSize: 64, alpha: alpha)
    default:
        let back = CGRect(x: center.x - 28, y: center.y - 22, width: 38, height: 38)
        rounded(back, 9, fill: nil, stroke: cream.withAlphaComponent(0.55 * alpha), line: 2)
        let front = CGRect(x: center.x - 8, y: center.y - 8, width: 38, height: 38)
        rounded(front, 9, fill: cream.withAlphaComponent(0.9 * alpha))
    }
}

func makeQRImage(_ text: String) -> NSImage? {
    guard let data = text.data(using: .utf8), let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
    filter.setValue(data, forKey: "inputMessage")
    filter.setValue("M", forKey: "inputCorrectionLevel")
    guard let output = filter.outputImage else { return nil }
    let scale: CGFloat = 10
    let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
    let rep = NSCIImageRep(ciImage: scaled)
    let image = NSImage(size: rep.size)
    image.addRepresentation(rep)
    return image
}

func drawBackground(_ t: Double, in size: CGSize) {
    if let grad = NSGradient(colors: [col(0x111B21), col(0x080C10)]) {
        grad.draw(in: CGRect(origin: .zero, size: size), angle: 270)
    }
    if let glow = NSGradient(colors: [col(0x1D3334, 0.85), col(0x1D3334, 0)]) {
        glow.draw(fromCenter: CGPoint(x: size.width / 2, y: 20), radius: 0,
                  toCenter: CGPoint(x: size.width / 2, y: 20), radius: 720, options: [])
    }
    let bar = CGRect(x: 0, y: 0, width: size.width * CGFloat(min(1, t / DURATION)), height: 4)
    cream.withAlphaComponent(0.6).setFill()
    bar.fill()
}

func drawScene1(_ t: Double) {
    guard t < 3.2 else { return }
    let a = appear(t, 0.15, 0.7)
    drawAppIcon(center: CGPoint(x: 640, y: 222), contentSize: 176 * (0.9 + 0.1 * a), alpha: a)
    drawText("Vibe Phone", CGRect(x: 0, y: 322, width: 1280, height: 68), size: 54, weight: .bold, color: textMain, align: .center, alpha: appear(t, 0.45))
    drawText("用 iPhone 控制你的 Mac", CGRect(x: 0, y: 398, width: 1280, height: 36), size: 23, weight: .regular, color: textDim, align: .center, alpha: appear(t, 0.7))

    let chips = ["语音输入", "触控板", "快捷圆盘", "应用切换"]
    let widths = chips.map { textWidth($0, size: 16, weight: .semibold) + 36 }
    let gap: CGFloat = 14
    let total = widths.reduce(0, +) + gap * CGFloat(chips.count - 1)
    var x = (1280 - total) / 2
    for (i, chip) in chips.enumerated() {
        let a = appear(t, 1.15 + Double(i) * 0.14)
        if a > 0 {
            let rect = CGRect(x: x, y: 466 + (1 - a) * 16, width: widths[i], height: 42)
            rounded(rect, 21, fill: col(0xFFFFFF, 0.07 * a), stroke: col(0xFFFFFF, 0.16 * a), line: 1)
            drawText(chip, rect, size: 16, weight: .semibold, color: cream, align: .center, alpha: a)
        }
        x += widths[i] + gap
    }
    drawText("原生连接面板 · 二维码扫码连接 · 自定义连接码 · 局域网 / 组网可用",
             CGRect(x: 0, y: 552, width: 1280, height: 28), size: 15, weight: .regular,
             color: textDim.withAlphaComponent(0.8), align: .center, alpha: appear(t, 1.9))
}

func drawScene2(_ t: Double, panel: NSImage?) {
    let l = t - 3.2
    guard l >= 0, l < 4.0 else { return }
    drawText("① 启动 Mac 端", CGRect(x: 80, y: 84, width: 620, height: 54), size: 34, weight: .bold, color: textMain, alpha: appear(l, 0.05))
    drawText("原生面板直接显示连接信息，无需翻终端", CGRect(x: 80, y: 142, width: 620, height: 32), size: 18, weight: .regular, color: textDim, alpha: appear(l, 0.2))

    let items: [(String, String)] = [
        ("连接码", "随机生成，可复制、隐藏、自定义"),
        ("服务地址", "同一 Wi-Fi 或节点小宝等组网 IP"),
        ("二维码", "iPhone 扫码自动填入并测试")
    ]
    for (i, item) in items.enumerated() {
        let a = appear(l, 0.45 + Double(i) * 0.2)
        let y: CGFloat = 214 + CGFloat(i) * 82
        cream.withAlphaComponent(0.9 * a).setFill()
        NSBezierPath(ovalIn: CGRect(x: 82, y: y + 12, width: 10, height: 10)).fill()
        drawText(item.0, CGRect(x: 108, y: y - 4, width: 480, height: 32), size: 19, weight: .bold, color: creamBright, alpha: a)
        drawText(item.1, CGRect(x: 108, y: y + 26, width: 520, height: 28), size: 15, weight: .regular, color: textDim, alpha: a)
    }
    let a = appear(l, 1.15)
    let tip = CGRect(x: 80, y: 472, width: 520, height: 52)
    rounded(tip, 12, fill: col(0xFFFFFF, 0.05 * a), stroke: col(0xFFFFFF, 0.12 * a))
    drawText("首次使用点「去授权」，在系统设置中允许辅助功能",
             tip.insetBy(dx: 14, dy: 0), size: 14.5, weight: .medium, color: textMain.withAlphaComponent(0.9), alpha: a)

    if let panel {
        let pa = appear(l, 0.1, 0.65)
        let ph: CGFloat = 566
        let pw: CGFloat = 440 * ph / 707
        let rect = CGRect(x: 806, y: 88 + (1 - pa) * 26, width: pw, height: ph)
        if pa > 0.05 {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current?.cgContext.setShadow(offset: .zero, blur: 46, color: col(0x6FD9A0, 0.18 * pa).cgColor)
            rounded(rect, 16, fill: col(0x0F171C, pa))
            NSGraphicsContext.restoreGraphicsState()
        }
        drawImage(panel, in: rect, alpha: pa, corner: 14, shadow: true)
    }
}

func drawScene3(_ t: Double, qr: NSImage?) {
    let l = t - 7.2
    guard l >= 0, l < 4.2 else { return }
    drawText("② iPhone 连接", CGRect(x: 80, y: 84, width: 620, height: 54), size: 34, weight: .bold, color: textMain, alpha: appear(l, 0.05))
    drawText("设置 → 扫码填入，或填写地址与连接码后测试", CGRect(x: 80, y: 142, width: 720, height: 32), size: 18, weight: .regular, color: textDim, alpha: appear(l, 0.2))

    let a0 = appear(l, 0.15, 0.6)
    let phone = CGRect(x: 150, y: 200 + (1 - a0) * 26, width: 300, height: 420)
    rounded(phone, 38, fill: col(0x1C242A, a0), stroke: col(0x3B4850, a0), line: 2)
    let screen = phone.insetBy(dx: 11, dy: 11)
    rounded(screen, 28, fill: col(0x0C1216, a0))
    drawText("设置", CGRect(x: screen.minX, y: screen.minY + 10, width: screen.width, height: 26), size: 15, weight: .bold, color: textMain.withAlphaComponent(0.85), align: .center, alpha: a0)
    drawText("完成", CGRect(x: screen.maxX - 54, y: screen.minY + 10, width: 40, height: 26), size: 12, weight: .semibold, color: cream, align: .right, alpha: a0)

    let rowY = screen.minY + 50
    drawText("连接 Mac", CGRect(x: screen.minX + 18, y: rowY, width: 120, height: 24), size: 12, weight: .bold, color: textDim, alpha: a0)
    let connected = l >= 3.0
    let pill = CGRect(x: screen.maxX - 98, y: rowY - 1, width: 78, height: 24)
    rounded(pill, 12, fill: connected ? col(0x123A22, a0) : col(0xFFFFFF, 0.07 * a0),
            stroke: connected ? col(0x2E7A4A, a0) : col(0xFFFFFF, 0.14 * a0), line: 1)
    (connected ? green : col(0x8B9B96, 0.8)).withAlphaComponent(a0).setFill()
    NSBezierPath(ovalIn: CGRect(x: pill.minX + 9, y: pill.midY - 3, width: 6, height: 6)).fill()
    drawText(connected ? "已连接" : "未连接", CGRect(x: pill.minX + 19, y: pill.minY, width: 56, height: 24),
             size: 10.5, weight: .bold, color: connected ? col(0x8FDFA7, a0) : col(0xFFFFFF, 0.55 * a0))

    let fx = screen.minX + 16
    let fw = screen.width - 32
    let field1 = CGRect(x: fx, y: rowY + 38, width: fw, height: 38)
    rounded(field1, 9, fill: col(0x0D1317, a0), stroke: col(0x263138, a0))
    drawText("http://192.168.3.39:8765", field1.insetBy(dx: 11, dy: 0), size: 11.5, weight: .regular, color: creamBright, alpha: a0, mono: true)
    let field2 = CGRect(x: fx, y: field1.maxY + 8, width: fw, height: 38)
    rounded(field2, 9, fill: col(0x0D1317, a0), stroke: col(0x263138, a0))
    drawText("••••••••", field2.insetBy(dx: 11, dy: 0), size: 13, weight: .bold, color: creamBright, alpha: a0, mono: true)

    let btn = CGRect(x: fx, y: field2.maxY + 14, width: fw, height: 42)
    if l > 2.0 && l < 3.0 {
        let pulse = CGFloat(sin((l - 2.0) * .pi * 2))
        if pulse > 0 {
            rounded(btn.insetBy(dx: -4, dy: -4), 14, fill: nil, stroke: cream.withAlphaComponent(0.35 * pulse * a0), line: 2)
        }
    }
    rounded(btn, 11, fill: cream.withAlphaComponent(a0))
    drawText("测试连接", btn, size: 15, weight: .bold, color: col(0x14180F, a0), align: .center, alpha: a0)

    let scan = CGRect(x: fx, y: btn.maxY + 10, width: fw, height: 40)
    rounded(scan, 11, fill: col(0xFFFFFF, 0.06 * a0), stroke: cream.withAlphaComponent(0.45 * a0), line: 1.2)
    drawText("扫码填入地址和连接码", scan, size: 12.5, weight: .bold, color: cream, align: .center, alpha: a0)
    drawText("扫描 Mac 面板二维码即可自动填入", CGRect(x: fx, y: scan.maxY + 12, width: fw, height: 20),
             size: 10.5, weight: .regular, color: textDim, align: .center, alpha: a0)

    let aq = appear(l, 0.6, 0.6)
    let card = CGRect(x: 650, y: 236 + (1 - aq) * 24, width: 280, height: 320)
    rounded(card, 18, fill: col(0x11181D, aq), stroke: col(0x2A343C, aq), line: 1)
    let qrs = CGRect(x: card.midX - 80, y: card.minY + 26, width: 160, height: 160)
    rounded(qrs, 14, fill: col(0xFFFFFF, aq))
    if let qr { drawImage(qr, in: qrs.insetBy(dx: 12, dy: 12), alpha: aq) }
    drawText("Mac 面板二维码", CGRect(x: card.minX, y: qrs.maxY + 16, width: card.width, height: 26), size: 15, weight: .bold, color: textMain, align: .center, alpha: aq)
    drawText("iPhone 相机或 App 扫码直连", CGRect(x: card.minX, y: qrs.maxY + 44, width: card.width, height: 22), size: 12, weight: .regular, color: textDim, align: .center, alpha: aq)

    let ac = appear(l, 2.8, 0.4)
    let hint = CGRect(x: 650, y: 580, width: 280, height: 44)
    rounded(hint, 22, fill: col(0x123A22, 0.9 * ac), stroke: col(0x2E7A4A, ac), line: 1)
    drawText("测试通过 · 已连接 Mac", hint, size: 14, weight: .bold, color: col(0x8FDFA7), align: .center, alpha: ac)
}

func drawScene4(_ t: Double) {
    let l = t - 11.4
    guard l >= 0, l < 3.6 else { return }
    drawText("③ 开始控制 Mac", CGRect(x: 80, y: 84, width: 620, height: 54), size: 34, weight: .bold, color: textMain, alpha: appear(l, 0.05))
    drawText("回到主界面即可使用", CGRect(x: 80, y: 142, width: 620, height: 32), size: 18, weight: .regular, color: textDim, alpha: appear(l, 0.2))

    let cards: [(String, String, String, Double)] = [
        ("触控板", "滑动移动指针\n轻点单击 · 按住拖动", "trackpad", 0.35),
        ("语音圆盘", "按住说话\n识别结果输入 Mac", "voice", 0.55),
        ("应用切换", "切换前台应用\n正常退出当前应用", "apps", 0.75)
    ]
    let cardW: CGFloat = 340
    let cardH: CGFloat = 350
    let gap: CGFloat = 40
    let startX = (1280 - (cardW * 3 + gap * 2)) / 2
    for (i, card) in cards.enumerated() {
        let a = appear(l, card.3)
        let rect = CGRect(x: startX + CGFloat(i) * (cardW + gap), y: 196 + (1 - a) * 28, width: cardW, height: cardH)
        rounded(rect, 20, fill: col(0x121A20, a), stroke: col(0x2A343C, a), line: 1)
        let iconRect = CGRect(x: rect.midX - 48, y: rect.minY + 36, width: 96, height: 96)
        rounded(iconRect, 26, fill: col(0xFFFFFF, 0.05 * a), stroke: col(0xFFFFFF, 0.1 * a))
        drawFeatureIcon(card.2, center: CGPoint(x: iconRect.midX, y: iconRect.midY), alpha: a)
        drawText(card.0, CGRect(x: rect.minX, y: rect.minY + 158, width: rect.width, height: 34), size: 22, weight: .bold, color: textMain, align: .center, alpha: a)
        drawText(card.1, CGRect(x: rect.minX + 24, y: rect.minY + 198, width: rect.width - 48, height: 72), size: 15, weight: .regular, color: textDim, align: .center, alpha: a, lineSpacing: 6)
    }
    let a = appear(l, 1.25)
    drawText("手机与 Mac 同一 Wi-Fi 即可；节点小宝 / Tailscale 等组网同样可用",
             CGRect(x: 0, y: 588, width: 1280, height: 30), size: 15, weight: .regular,
             color: textDim.withAlphaComponent(0.8), align: .center, alpha: a)
}

func drawScene5(_ t: Double) {
    let l = t - 15.0
    guard l >= 0 else { return }
    let a = appear(l, 0.1, 0.6)
    drawAppIcon(center: CGPoint(x: 640, y: 244), contentSize: 124 * (0.9 + 0.1 * a), alpha: a)
    drawText("Vibe Phone", CGRect(x: 0, y: 318, width: 1280, height: 60), size: 42, weight: .bold, color: textMain, align: .center, alpha: appear(l, 0.3))
    drawText("开源 · MIT License", CGRect(x: 0, y: 388, width: 1280, height: 30), size: 18, weight: .semibold, color: cream, align: .center, alpha: appear(l, 0.5))
    drawText("欢迎 Star · Issue · Pull Request", CGRect(x: 0, y: 426, width: 1280, height: 28), size: 15, weight: .regular, color: textDim, align: .center, alpha: appear(l, 0.65))
    drawText("by Ailler", CGRect(x: 0, y: 470, width: 1280, height: 30), size: 17, weight: .semibold, color: cream, align: .center, alpha: appear(l, 0.85))
}

func render(t: Double, ctx: CGContext, panel: NSImage?, qr: NSImage?) {
    ctx.saveGState()
    ctx.translateBy(x: 0, y: H)
    ctx.scaleBy(x: 1, y: -1)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
    drawBackground(t, in: CGSize(width: W, height: H))
    if t < 3.2 { drawScene1(t) }
    else if t < 7.2 { drawScene2(t, panel: panel) }
    else if t < 11.4 { drawScene3(t, qr: qr) }
    else if t < 15.0 { drawScene4(t) }
    else { drawScene5(t) }
    if t >= 3.2 {
        drawAppIcon(center: CGPoint(x: 46, y: 42), contentSize: 30, alpha: 0.9)
        drawText("VIBE PHONE", CGRect(x: 68, y: 28, width: 200, height: 28), size: 13, weight: .bold, color: textDim, alpha: 0.85)
    }
    NSGraphicsContext.restoreGraphicsState()
    ctx.restoreGState()
}

let cs = CGColorSpaceCreateDeviceRGB()
let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue

let panel = NSImage(contentsOf: root.appendingPathComponent("docs/screenshots/mac-panel.png"))
let qr = makeQRImage("http://192.168.3.39:8765/#vibe-demo")

// MARK: MP4
let mp4URL = root.appendingPathComponent("docs/demo.mp4")
try? FileManager.default.removeItem(at: mp4URL)
let writer = try AVAssetWriter(outputURL: mp4URL, fileType: .mp4)
let settings: [String: Any] = [
    AVVideoCodecKey: AVVideoCodecType.h264,
    AVVideoWidthKey: Int(W),
    AVVideoHeightKey: Int(H),
    AVVideoCompressionPropertiesKey: [
        AVVideoAverageBitRateKey: 2_200_000,
        AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel
    ]
]
let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
input.expectsMediaDataInRealTime = false
let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
    kCVPixelBufferWidthKey as String: Int(W),
    kCVPixelBufferHeightKey as String: Int(H)
])
writer.add(input)
writer.startWriting()
writer.startSession(atSourceTime: .zero)

for frame in 0..<TOTAL_FRAMES {
    while !input.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.002) }
    var buffer: CVPixelBuffer?
    CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &buffer)
    guard let pb = buffer else { continue }
    CVPixelBufferLockBaseAddress(pb, [])
    if let ctx = CGContext(data: CVPixelBufferGetBaseAddress(pb), width: Int(W), height: Int(H),
                           bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pb),
                           space: cs, bitmapInfo: bitmapInfo) {
        render(t: Double(frame) / FPS, ctx: ctx, panel: panel, qr: qr)
    }
    CVPixelBufferUnlockBaseAddress(pb, [])
    adaptor.append(pb, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(FPS)))
}
input.markAsFinished()
let sem = DispatchSemaphore(value: 0)
writer.finishWriting { sem.signal() }
sem.wait()
print("mp4:", mp4URL.path)

// MARK: GIF (640x360, 10 fps)
let gifURL = root.appendingPathComponent("docs/demo.gif")
try? FileManager.default.removeItem(at: gifURL)
let gifFPS: Double = 10
let gifFrames = Int(DURATION * gifFPS)
let gw = 640, gh = 360
guard let dest = CGImageDestinationCreateWithURL(gifURL as CFURL, UTType.gif.identifier as CFString, gifFrames, nil) else { exit(1) }
CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
let frameProps: [CFString: Any] = [
    kCGImagePropertyGIFDictionary: [
        kCGImagePropertyGIFDelayTime: 1.0 / gifFPS,
        kCGImagePropertyGIFUnclampedDelayTime: 1.0 / gifFPS
    ]
]
for i in 0..<gifFrames {
    let t = Double(i) / gifFPS
    guard let full = CGContext(data: nil, width: Int(W), height: Int(H), bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: bitmapInfo) else { continue }
    render(t: t, ctx: full, panel: panel, qr: qr)
    guard let image = full.makeImage(),
          let small = CGContext(data: nil, width: gw, height: gh, bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: bitmapInfo) else { continue }
    small.interpolationQuality = .high
    small.draw(image, in: CGRect(x: 0, y: 0, width: gw, height: gh))
    if let scaled = small.makeImage() {
        CGImageDestinationAddImage(dest, scaled, frameProps as CFDictionary)
    }
}
CGImageDestinationFinalize(dest)
print("gif:", gifURL.path)
