import AppKit
import SwiftUI
import CoreImage
import Security

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xff) / 255,
                  green: Double((hex >> 8) & 0xff) / 255,
                  blue: Double(hex & 0xff) / 255,
                  opacity: alpha)
    }
}

struct LocalStatus: Decodable {
    let ok: Bool
    let permission: Bool
    let ips: [String]
    let port: Int
}

final class ServerController {
    private var process: Process?
    private let resources: URL

    init(resources: URL) { self.resources = resources }

    func fetchStatus() async -> LocalStatus? {
        guard let url = URL(string: "http://127.0.0.1:8765/api/local-status") else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 1.2
        request.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              let status = try? JSONDecoder().decode(LocalStatus.self, from: data) else { return nil }
        return status
    }

    private func findPython() -> String? {
        for path in ["/opt/homebrew/bin/python3", "/usr/local/bin/python3", "/usr/bin/python3"] {
            if FileManager.default.isExecutableFile(atPath: path) { return path }
        }
        return nil
    }

    func ensureRunning() async {
        if await fetchStatus() != nil { return }
        guard let python = findPython() else { return }
        if let running = process, running.isRunning { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: python)
        p.arguments = ["server.py"]
        p.currentDirectoryURL = resources
        var env = ProcessInfo.processInfo.environment
        // No VIBE_TOKEN here: the server reads the token file each request, so
        // editing the code in the panel takes effect immediately.
        env["VIBE_PARENT_PID"] = String(ProcessInfo.processInfo.processIdentifier)
        env["PYTHONUNBUFFERED"] = "1"
        p.environment = env
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do {
            try p.run()
            process = p
        } catch {
            process = nil
        }
    }

    func stop() {
        if let p = process, p.isRunning { p.terminate() }
        process = nil
    }
}

enum TokenStore {
    static let file = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/VibeService/connection.token")

    static func loadOrCreate() -> String {
        if let existing = try? String(contentsOf: file, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines),
           existing.range(of: "^[A-Za-z0-9_-]{4,128}$", options: .regularExpression) != nil {
            return existing
        }
        var bytes = [UInt8](repeating: 0, count: 12)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let token = Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        _ = save(token)
        return token
    }

    static func save(_ token: String) -> Bool {
        do {
            let dir = file.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let temp = dir.appendingPathComponent("connection.token.tmp")
            try Data(token.utf8).write(to: temp, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: temp.path)
            if FileManager.default.fileExists(atPath: file.path) {
                _ = try FileManager.default.replaceItemAt(file, withItemAt: temp)
            } else {
                try FileManager.default.moveItem(at: temp, to: file)
            }
            return true
        } catch {
            return false
        }
    }
}

func makeQRImage(_ text: String) -> NSImage? {
    guard let data = text.data(using: .utf8),
          let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
    filter.setValue(data, forKey: "inputMessage")
    filter.setValue("M", forKey: "inputCorrectionLevel")
    guard let output = filter.outputImage else { return nil }
    let scale: CGFloat = 10
    let pad: CGFloat = 4 * scale
    let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
    let canvas = CGRect(x: 0, y: 0, width: scaled.extent.width + pad * 2, height: scaled.extent.height + pad * 2)
    let background = CIImage(color: .white).cropped(to: canvas)
    let centered = scaled.transformed(by: CGAffineTransform(translationX: pad, y: pad))
    let combined = centered.composited(over: background)
    let rep = NSCIImageRep(ciImage: combined)
    let image = NSImage(size: rep.size)
    image.addRepresentation(rep)
    return image
}

@MainActor
final class PanelModel: ObservableObject {
    @Published var token: String
    @Published var ips: [String] = []
    @Published var port = 8765
    @Published var permission = false
    @Published var running = false
    @Published var starting = true
    @Published var hidden = false
    @Published var selectedIP = 0
    @Published var toast: String?
    @Published var qrImage: NSImage?
    @Published var editingToken = false
    @Published var draftToken = ""
    @Published var tokenError: String?

    private let server: ServerController
    private var pollTask: Task<Void, Never>?

    init(server: ServerController) {
        self.server = server
        let value = TokenStore.loadOrCreate()
        self.token = value
        self.qrImage = makeQRImage("http://127.0.0.1:8765/#\(value)")
    }

    func start() {
        Task {
            await server.ensureRunning()
            for _ in 0..<32 {
                if await refresh() { break }
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
            starting = false
            startPolling()
        }
    }

    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                await self?.refresh()
            }
        }
    }

    @discardableResult
    func refresh() async -> Bool {
        guard let status = await server.fetchStatus() else {
            running = false
            return false
        }
        running = true
        permission = status.permission
        let latest = status.ips.isEmpty ? ["127.0.0.1"] : status.ips
        if port != status.port {
            port = status.port
            updateQR()
        }
        if latest != ips {
            ips = latest
            selectedIP = min(selectedIP, latest.count - 1)
            updateQR()
        }
        return true
    }

    var currentIP: String { ips.indices.contains(selectedIP) ? ips[selectedIP] : "127.0.0.1" }
    var address: String { "http://\(currentIP):\(port)" }
    var link: String { "\(address)/#\(token)" }

    func updateQR() {
        qrImage = makeQRImage(link)
    }

    func beginEditToken() {
        draftToken = token
        tokenError = nil
        editingToken = true
    }

    func cancelEditToken() {
        editingToken = false
        tokenError = nil
    }

    func saveToken() {
        let value = draftToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.range(of: "^[A-Za-z0-9_-]{6,32}$", options: .regularExpression) != nil else {
            tokenError = "请输入 6–32 位字母、数字、- 或 _"
            return
        }
        guard TokenStore.save(value) else {
            tokenError = "保存失败，请检查本机文件权限"
            return
        }
        token = value
        editingToken = false
        tokenError = nil
        updateQR()
        flash("连接码已更新，手机端请填写新连接码")
    }

    func copy(_ text: String, _ label: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        flash("\(label)已复制")
    }

    func flash(_ message: String) {
        toast = message
        let current = message
        Task {
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if toast == current { toast = nil }
        }
    }

    func openWebControl() {
        guard let url = URL(string: "http://127.0.0.1:\(port)/#\(token)") else { return }
        NSWorkspace.shared.open(url)
    }

    func openAccessibilitySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else { return }
        NSWorkspace.shared.open(url)
    }

    func quit() {
        pollTask?.cancel()
        server.stop()
        NSApp.terminate(nil)
    }
}

struct PillStyle: ButtonStyle {
    var prominent = false
    var danger = false

    func makeBody(configuration: Configuration) -> some View {
        let fill: Color = prominent ? Color(hex: 0xd9c89d) : danger ? Color(hex: 0x3a2422) : Color(hex: 0x1d292f)
        let border: Color = prominent ? Color(hex: 0xe6d7b2) : danger ? Color(hex: 0x5a3631) : Color(hex: 0x35434a)
        let fg: Color = prominent ? Color(hex: 0x1a201b) : danger ? Color(hex: 0xf0a79c) : Color(hex: 0xdce6e0)
        configuration.label
            .font(.system(size: 12, weight: prominent ? .bold : .semibold))
            .foregroundStyle(fg)
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(fill))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(border, lineWidth: 1))
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

struct CardStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(hex: 0x161e24)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color(hex: 0x2a343c), lineWidth: 1))
    }
}

extension View {
    func card() -> some View { modifier(CardStyle()) }
}

func sectionTitle(_ text: String) -> some View {
    Text(text)
        .font(.system(size: 11, weight: .bold))
        .kerning(0.6)
        .foregroundStyle(Color(hex: 0xe4ead9))
}

struct PanelView: View {
    @ObservedObject var model: PanelModel
    @FocusState private var tokenFieldFocused: Bool

    var body: some View {
        ZStack(alignment: .bottom) {
            LinearGradient(colors: [Color(hex: 0x131c21), Color(hex: 0x0b1014)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            VStack(alignment: .leading, spacing: 12) {
                header
                tokenCard
                addressCard
                qrCard
                permissionCard
                footer
                Text("连接码可控制这台 Mac 的输入、鼠标与应用，仅限可信局域网使用，请勿分享二维码或链接。")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color(hex: 0x778782))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(18)
            if let toast = model.toast {
                Text(toast)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color(hex: 0xdff0e3))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(Color(hex: 0x22312b)))
                    .overlay(Capsule().stroke(Color(hex: 0x3c5a48), lineWidth: 1))
                    .padding(.bottom, 14)
            }
        }
        .frame(width: 440)
        .preferredColorScheme(.dark)
        .onChange(of: model.selectedIP) { _ in model.updateQR() }
    }

    private var header: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [Color(hex: 0xf3e7c9), Color(hex: 0xd5c49b), Color(hex: 0x8f8060)],
                                         center: .init(x: 0.34, y: 0.3), startRadius: 2, endRadius: 42))
                    .frame(width: 42, height: 42)
                    .shadow(color: Color(hex: 0xcbb98d).opacity(0.25), radius: 10)
                Circle().fill(Color(hex: 0x10191b)).frame(width: 14, height: 14)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("VIBE 服务").font(.system(size: 15, weight: .bold)).foregroundStyle(Color(hex: 0xe8eee9))
                Text("Mac 端连接面板").font(.system(size: 11)).foregroundStyle(Color(hex: 0x8b9b96))
            }
            Spacer()
            statusPill
        }
    }

    private var statusPill: some View {
        let ok = model.running
        let tint = ok ? Color(hex: 0xb8d9bd) : Color(hex: 0xf0cfa0)
        let dot = ok ? Color(hex: 0x72d18d) : Color(hex: 0xe0a85c)
        let label = ok ? "运行中" : (model.starting ? "正在启动" : "服务未启动")
        return HStack(spacing: 6) {
            Circle().fill(dot).frame(width: 7, height: 7)
            Text(label).font(.system(size: 11, weight: .semibold))
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Capsule().fill(ok ? Color(hex: 0x15241d) : Color(hex: 0x2b2418)))
        .overlay(Capsule().stroke(ok ? Color(hex: 0x294537) : Color(hex: 0x4a3c2a), lineWidth: 1))
    }

    private var tokenCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            sectionTitle("连接码")
            if model.editingToken {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        TextField("输入新的连接码", text: $model.draftToken)
                            .textFieldStyle(.plain)
                            .font(.system(size: 16, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Color(hex: 0xf0e4c4))
                            .focused($tokenFieldFocused)
                            .onSubmit { model.saveToken() }
                        Button("保存") { model.saveToken() }.buttonStyle(PillStyle(prominent: true))
                        Button("取消") { model.cancelEditToken() }.buttonStyle(PillStyle())
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(hex: 0x0d1317)))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color(hex: 0x263138), lineWidth: 1))
                    Text(model.tokenError ?? "6–32 位字母、数字、- 或 _；保存后立即生效，手机端需同步改为新连接码。")
                        .font(.system(size: 11))
                        .foregroundStyle(model.tokenError == nil ? Color(hex: 0x8b9b96) : Color(hex: 0xf0a79c))
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                HStack(spacing: 8) {
                    Text(model.hidden ? String(repeating: "•", count: 12) : model.token)
                        .font(.system(size: 20, weight: .bold, design: .monospaced))
                        .foregroundStyle(Color(hex: 0xf0e4c4))
                        .textSelection(.enabled)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Spacer(minLength: 4)
                    Button {
                        model.hidden.toggle()
                    } label: {
                        Image(systemName: model.hidden ? "eye" : "eye.slash")
                    }
                    .buttonStyle(PillStyle())
                    .help(model.hidden ? "显示连接码" : "隐藏连接码")
                    Button {
                        model.beginEditToken()
                        DispatchQueue.main.async { tokenFieldFocused = true }
                    } label: {
                        Image(systemName: "pencil")
                    }
                    .buttonStyle(PillStyle())
                    .help("修改连接码")
                    Button {
                        model.copy(model.token, "连接码")
                    } label: {
                        Image(systemName: "doc.on.doc")
                    }
                    .buttonStyle(PillStyle())
                    .help("复制连接码")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(hex: 0x0d1317)))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color(hex: 0x263138), lineWidth: 1))
                Text("在 iPhone App「连接设置」中填写下方地址与连接码；连接码保存在本机，重启后不变，点铅笔可自定义。")
                    .font(.system(size: 11))
                    .foregroundStyle(Color(hex: 0x8b9b96))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .card()
    }

    private var addressCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("服务地址 · 同一局域网")
            if model.ips.isEmpty {
                Text("正在读取网络地址…")
                    .font(.system(size: 12))
                    .foregroundStyle(Color(hex: 0x8b9b96))
                    .padding(.vertical, 6)
            } else {
                ForEach(Array(model.ips.enumerated()), id: \.offset) { index, ip in
                    HStack(spacing: 8) {
                        Text(verbatim: "http://\(ip):\(String(model.port))")
                            .font(.system(size: 13, design: .monospaced))
                            .foregroundStyle(Color(hex: 0xf0e4c4))
                            .textSelection(.enabled)
                            .lineLimit(1)
                        if index == 0 && ip != "127.0.0.1" {
                            Text("推荐")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Color(hex: 0xa8d6b2))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(RoundedRectangle(cornerRadius: 5).fill(Color(hex: 0x1a3024)))
                                .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color(hex: 0x2c4e39), lineWidth: 1))
                        }
                        Spacer(minLength: 4)
                        Button("复制") { model.copy("http://\(ip):\(model.port)", "地址") }.buttonStyle(PillStyle())
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(hex: 0x0d1317)))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color(hex: 0x263138), lineWidth: 1))
                }
            }
        }
        .card()
    }

    private var qrCard: some View {
        HStack(alignment: .center, spacing: 14) {
            Group {
                if let image = model.qrImage {
                    Image(nsImage: image).interpolation(.none).resizable().scaledToFit()
                } else {
                    ProgressView()
                }
            }
            .frame(width: 104, height: 104)
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white))

            VStack(alignment: .leading, spacing: 7) {
                sectionTitle("手机扫码直连")
                Text("iPhone 相机扫描二维码，打开网页遥控器并自动保存连接码；也可直接复制链接。")
                    .font(.system(size: 11))
                    .foregroundStyle(Color(hex: 0x8b9b96))
                    .fixedSize(horizontal: false, vertical: true)
                if model.ips.count > 1 {
                    Picker("", selection: $model.selectedIP) {
                        ForEach(Array(model.ips.enumerated()), id: \.offset) { index, ip in
                            Text(ip == "127.0.0.1" ? "仅本机 (\(ip))" : ip).tag(index)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 200, alignment: .leading)
                }
                Button("复制扫码链接") { model.copy(model.link, "扫码链接") }.buttonStyle(PillStyle())
            }
            Spacer(minLength: 0)
        }
        .card()
    }

    private var permissionCard: some View {
        HStack(alignment: .top, spacing: 10) {
            Text(model.permission ? "已授权" : "未授权")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(model.permission ? Color(hex: 0x8fdfa7) : Color(hex: 0xf0a79c))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 6).fill(model.permission ? Color(hex: 0x1c3527) : Color(hex: 0x392523)))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(model.permission ? Color(hex: 0x2e5540) : Color(hex: 0x5a3631), lineWidth: 1))
            Text(model.permission
                 ? "辅助功能已授权，按键、鼠标与滚动指令可正常发送。"
                 : "尚未获得辅助功能授权，请在「系统设置 → 隐私与安全性 → 辅助功能」中允许 Vibe 服务（或启动它的终端 / Python）。")
                .font(.system(size: 11))
                .foregroundStyle(Color(hex: 0xa9b8b2))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            if !model.permission {
                Button("去授权") { model.openAccessibilitySettings() }.buttonStyle(PillStyle())
            }
        }
        .card()
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Button("打开网页遥控器") { model.openWebControl() }.buttonStyle(PillStyle(prominent: true))
            Button("刷新") {
                Task {
                    await model.refresh()
                    model.flash("已刷新连接信息")
                }
            }.buttonStyle(PillStyle())
            Spacer()
            Button("退出服务") { model.quit() }.buttonStyle(PillStyle(danger: true))
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow!
    private var server: ServerController!
    private var model: PanelModel!

    func applicationDidFinishLaunching(_ notification: Notification) {
        let resources = Bundle.main.resourceURL ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        server = ServerController(resources: resources)
        model = PanelModel(server: server)

        let hosting = NSHostingController(rootView: PanelView(model: model))
        let size = hosting.sizeThatFits(in: NSSize(width: 440, height: 2000))
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: max(size.height, 560)),
                          styleMask: [.titled, .closable, .miniaturizable],
                          backing: .buffered,
                          defer: false)
        window.contentViewController = hosting
        window.title = "Vibe 服务"
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(srgbRed: 0.043, green: 0.063, blue: 0.078, alpha: 1)
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        model.start()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { window.makeKeyAndOrderFront(nil) }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        server.stop()
    }
}

@main
@MainActor
struct VibeServiceApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }
}
