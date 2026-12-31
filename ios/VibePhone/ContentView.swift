import SwiftUI

private struct WheelSegment: Shape {
    let start: Double
    let end: Double
    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let outer = max(1, min(rect.width, rect.height) / 2 - 1)
        let inner = outer * 0.52
        let corner = min(7, (outer - inner) * 0.22)
        let startAngle = start + 1.0, endAngle = end - 1.0
        let outerInset = Double(corner / outer) * 180 / .pi
        let innerInset = Double(corner / inner) * 180 / .pi
        func point(_ radius: CGFloat, _ angle: Double) -> CGPoint {
            let radians = angle * .pi / 180
            return CGPoint(x: center.x + radius * cos(radians), y: center.y + radius * sin(radians))
        }
        var path = Path()
        path.move(to: point(outer, startAngle + outerInset))
        path.addArc(center: center, radius: outer, startAngle: .degrees(startAngle + outerInset), endAngle: .degrees(endAngle - outerInset), clockwise: false)
        path.addQuadCurve(to: point(outer - corner, endAngle), control: point(outer, endAngle))
        path.addLine(to: point(inner + corner, endAngle))
        path.addQuadCurve(to: point(inner, endAngle - innerInset), control: point(inner, endAngle))
        path.addArc(center: center, radius: inner, startAngle: .degrees(endAngle - innerInset), endAngle: .degrees(startAngle + innerInset), clockwise: true)
        path.addQuadCurve(to: point(inner + corner, startAngle), control: point(inner, startAngle))
        path.addLine(to: point(outer - corner, startAngle))
        path.addQuadCurve(to: point(outer, startAngle + outerInset), control: point(outer, startAngle))
        path.closeSubpath()
        return path
    }
}

private struct WheelPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .brightness(configuration.isPressed ? 0.22 : 0)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

private struct GrainOverlay: View {
    @State private var image: UIImage?
    var body: some View {
        Group {
            if let image { Image(uiImage: image).resizable().interpolation(.none) }
        }
        .allowsHitTesting(false)
        .onAppear {
            guard image == nil else { return }
            let size = CGSize(width: 300, height: 220)
            image = UIGraphicsImageRenderer(size: size).image { ctx in
                UIColor(red: 0.91, green: 0.89, blue: 0.83, alpha: 0.04).setFill()
                for y in stride(from: 3, to: Int(size.height), by: 6) {
                    for x in stride(from: 3, to: Int(size.width), by: 6) {
                        ctx.fill(CGRect(x: CGFloat(x), y: CGFloat(y), width: 0.8, height: 0.8))
                    }
                }
            }
        }
    }
}

private struct TrackpadKeyPair: View {
    let dragging: String?
    let failed: Bool
    let shortAction: (String) -> Void
    let pressAction: (String) async -> Void
    let dragDelta: (CGSize) -> Void
    let releaseAction: (String) async -> Void
    @State private var holding: String? = nil
    @State private var armed: String? = nil
    @State private var dragStarted = false
    @State private var tapFlash: String? = nil
    @State private var tapFlashTask: Task<Void, Never>?
    @State private var armTask: Task<Void, Never>?
    @State private var pressTask: Task<Void, Never>?
    @State private var shake = false
    private let cream = Color(red: 0.91, green: 0.89, blue: 0.83)

    var body: some View {
        HStack(spacing: 0) {
            key("左键", button: "left")
            key("右键", button: "right")
        }
        .frame(height: 46)
        .background(LinearGradient(colors: [Color.white.opacity(0.06), Color.white.opacity(0.02)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
        .overlay(alignment: .top) { Rectangle().fill(cream.opacity(0.18)).frame(height: 1.2) }
        .overlay(
            RoundedRectangle(cornerRadius: 0).stroke(failed ? Color.red.opacity(0.7) : .clear, lineWidth: 1.4)
                .animation(nil, value: failed)
        )
        .offset(x: shake ? 3 : 0)
        .onChange(of: failed) { isFailed in
            guard isFailed else { return }
            UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
            withAnimation(.linear(duration: 0.06)) { shake = true }
            Task {
                try? await Task.sleep(nanoseconds: 120_000_000)
                withAnimation(.linear(duration: 0.06)) { shake = false }
                try? await Task.sleep(nanoseconds: 120_000_000)
                withAnimation(.linear(duration: 0.06)) { shake = true }
                try? await Task.sleep(nanoseconds: 120_000_000)
                withAnimation(.linear(duration: 0.06)) { shake = false }
            }
        }
        .onDisappear { cancelHold() }
    }

    private func key(_ title: String, button: String) -> some View {
        let isDrag = dragging == button
        let isArmed = armed == button && holding == button
        let isTap = tapFlash == button
        return Text(title)
            .font(.caption.weight(.semibold))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(isDrag ? Color.black.opacity(0.9) : cream.opacity(isArmed || isTap ? 1 : 0.78))
            .background {
                if isDrag {
                    LinearGradient(colors: [Color(red: 0.98, green: 0.96, blue: 0.90), cream],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                } else if isArmed {
                    cream.opacity(0.6)
                } else if isTap {
                    cream.opacity(0.14)
                } else {
                    Color.clear
                }
            }
            .scaleEffect(isArmed && !isDrag ? 0.98 : 1)
            .animation(.easeOut(duration: 0.12), value: isDrag || isArmed || isTap)
            .overlay(alignment: .leading) {
                if button == "right" { Rectangle().fill(cream.opacity(0.14)).frame(width: 1) }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if holding != button { beginHold(button) }
                    if !dragStarted && hypot(value.translation.width, value.translation.height) >= 8 {
                        startDrag(button, delta: value.translation)
                    }
                }
                .onEnded { _ in endHold(button) })
            .accessibilityElement()
            .accessibilityLabel(isDrag ? "\(title)拖动中，松开结束" : "\(title)，轻点单击，按住并滑动触控板拖动")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { shortAction(button) }
    }

    private func beginHold(_ button: String) {
        holding = button
        dragStarted = false
        armTask?.cancel()
        armTask = Task {
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard !Task.isCancelled, holding == button, !dragStarted else { return }
            armed = button
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        }
    }

    private func startDrag(_ button: String, delta: CGSize) {
        dragStarted = true
        armed = nil
        armTask?.cancel(); armTask = nil
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        pressTask = Task {
            await pressAction(button)
            dragDelta(delta)
        }
    }

    private func endHold(_ button: String) {
        holding = nil
        armed = nil
        armTask?.cancel(); armTask = nil
        let pending = pressTask; pressTask = nil
        let started = dragStarted
        dragStarted = false
        tapFlashTask?.cancel()
        withAnimation(.easeOut(duration: 0.15)) { tapFlash = button }
        tapFlashTask = Task {
            try? await Task.sleep(nanoseconds: 120_000_000)
            if !Task.isCancelled { withAnimation(.easeOut(duration: 0.15)) { tapFlash = nil } }
        }
        if started || dragging == button {
            Task { await pending?.value; await releaseAction(button) }
        } else {
            shortAction(button)
        }
    }

    private func cancelHold() {
        guard let button = holding else { return }
        holding = nil; armed = nil
        armTask?.cancel(); armTask = nil
        let pending = pressTask; pressTask = nil
        if dragStarted || dragging == button { Task { await pending?.value; await releaseAction(button) } }
        dragStarted = false
    }
}

struct MacApp: Identifiable {
    let pid: Int
    let bundle: String
    let name: String
    let active: Bool
    let icon: UIImage?
    var id: Int { pid }
}

@MainActor
final class MacConnection: ObservableObject {
    @AppStorage("macURL") var address = ""
    @AppStorage("connectionToken") var token = ""
    @Published var status = "未连接"
    @Published var lastProblem: String?
    @Published var appName = "预览未开启"
    @Published var preview = "开启预览，查看 Mac 当前应用和可读取的输入内容。"
    @Published var busy = false
    @Published var apps: [MacApp] = []
    @Published var appsMessage = "正在获取 Mac 应用…"
    @Published var dragging: String?
    @Published var switchingApp: Int?
    @Published var quitResult = ""
    @Published var toast: String? = nil
    @Published var toastFailed = false
    private var toastTask: Task<Void, Never>?
    private var dragID: String?
    private var dragHeartbeat: Task<Void, Never>?
    private var dragEnding = false
    private var previewTask: Task<Void, Never>?
    private var appsTask: Task<Void, Never>?
    private var pendingScroll = 0
    private var scrollTask: Task<Void, Never>?

    func queueScroll(_ lines: Int) {
        pendingScroll = max(-36, min(36, pendingScroll + lines))
        guard scrollTask == nil else { return }
        scrollTask = Task {
            defer { scrollTask = nil }
            while pendingScroll != 0 && !Task.isCancelled {
                if busy { try? await Task.sleep(nanoseconds: 50_000_000); continue }
                let amount = max(-12, min(12, pendingScroll))
                pendingScroll -= amount
                if !(await send("scroll_delta", lines: amount)) { pendingScroll = 0; break }
                try? await Task.sleep(nanoseconds: 40_000_000)
            }
        }
    }
    private var pendingX: Double = 0
    private var pendingY: Double = 0
    private var pointerTask: Task<Bool, Never>?

    func queueMove(dx: Double, dy: Double) {
        guard !dragEnding else { return }
        pendingX = max(-320, min(320, pendingX + dx))
        pendingY = max(-320, min(320, pendingY + dy))
        guard pointerTask == nil else { return }
        pointerTask = Task {
            defer { pointerTask = nil }
            while (abs(pendingX) >= 0.5 || abs(pendingY) >= 0.5) && !Task.isCancelled {
                if busy { try? await Task.sleep(nanoseconds: 30_000_000); continue }
                let x = max(-160, min(160, pendingX)), y = max(-160, min(160, pendingY))
                pendingX -= x; pendingY -= y
                if !(await send("mouse_move", dx: x, dy: y, dragID: dragID)) {
                    pendingX = 0; pendingY = 0; clearDrag(); return false
                }
                try? await Task.sleep(nanoseconds: 25_000_000)
            }
            pendingX = 0; pendingY = 0
            return !Task.isCancelled
        }
    }
    func click(_ button: String) async {
        guard dragging == nil else { return }
        if let pending = pointerTask, !(await pending.value) { return }
        while busy { try? await Task.sleep(nanoseconds: 30_000_000) }
        _ = await send(button == "right" ? "mouse_right" : "mouse_left")
    }
    private func clearDrag() {
        dragHeartbeat?.cancel(); dragHeartbeat = nil; dragID = nil; dragging = nil
    }
    func startDrag(_ button: String) async {
        guard dragging == nil else { return }
        if let pending = pointerTask, !(await pending.value) { return }
        while busy && !Task.isCancelled { try? await Task.sleep(nanoseconds: 30_000_000) }
        guard !Task.isCancelled else { return }
        let id = UUID().uuidString
        dragID = id; dragging = button
        if await send("drag_begin", dragID: id, button: button) {
            guard dragID == id else { return }
            dragHeartbeat = Task {
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    if Task.isCancelled { break }
                    if !busy {
                        if !(await send("drag_keepalive", dragID: id)) { clearDrag(); break }
                    }
                }
            }
        } else {
            // The response can be lost after the Mac received the press; request release anyway.
            let failure = status
            clearDrag()
            while busy { try? await Task.sleep(nanoseconds: 30_000_000) }
            _ = await send("drag_end", dragID: id)
            status = failure
        }
    }
    func endDrag() async {
        guard let id = dragID, !dragEnding else { return }
        dragEnding = true
        defer { dragEnding = false }
        dragHeartbeat?.cancel(); dragHeartbeat = nil
        pendingX = 0; pendingY = 0
        if let pending = pointerTask { _ = await pending.value }
        while busy && !Task.isCancelled { try? await Task.sleep(nanoseconds: 30_000_000) }
        if !Task.isCancelled { _ = await send("drag_end", dragID: id) }
        clearDrag()
    }
    @Published var previewEnabled = false

    func showToast(_ text: String, failed: Bool = false, duration: Double = 2.2) {
        toastTask?.cancel()
        toast = text; toastFailed = failed
        toastTask = Task {
            try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
            if !Task.isCancelled { toast = nil }
        }
    }

    func send(_ action: String, text: String? = nil, lines: Int? = nil, dx: Double? = nil, dy: Double? = nil, app: MacApp? = nil, dragID: String? = nil, button: String? = nil) async -> Bool {
        let silent = action == "apps" || action == "snapshot" || action == "drag_keepalive" || action == "mouse_move" || action == "scroll_delta"
        guard !busy else {
            status = "正在处理上一项操作"
            if !silent { UIImpactFeedbackGenerator(style: .light).impactOccurred(); showToast("正在处理上一项操作，请稍候", failed: true, duration: 1.4) }
            return false
        }
        guard let base = URL(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
              base.scheme == "http", base.host != nil,
              let url = URL(string: "/api/action", relativeTo: base)?.absoluteURL,
              !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            status = "请先设置 Mac 地址和连接码"; lastProblem = status
            if !silent { showToast(status, failed: true) }
            return false
        }
        busy = true; defer { busy = false }
        var req = URLRequest(url: url, timeoutInterval: action == "apps" ? 100 : 12)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(token.trimmingCharacters(in: .whitespacesAndNewlines), forHTTPHeaderField: "X-Vibe-Token")
        var payload: [String: Any] = ["action": action]
        if let text { payload["text"] = text }
        if let lines { payload["lines"] = lines }
        if let dx { payload["dx"] = dx }
        if let dy { payload["dy"] = dy }
        if let app { payload["pid"] = app.pid; payload["bundle"] = app.bundle }
        if let dragID { payload["drag_id"] = dragID }
        if let button { payload["button"] = button }
        do {
            req.httpBody = try JSONSerialization.data(withJSONObject: payload)
            let (data, response) = try await URLSession.shared.data(for: req)
            let result = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
            guard let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode) else {
                status = result["error"] as? String ?? "连接失败（请检查 Mac 服务与网络连接）"
                lastProblem = status
                if !silent { showToast(status, failed: true) }
                return false
            }
            if action == "snapshot" {
                appName = result["app"] as? String ?? "未知应用"
                if result["state"] as? String == "ok" {
                    let value = result["text"] as? String ?? ""
                    preview = value.isEmpty ? "输入框为空" : value
                } else { preview = "无法读取输入框：可能未授权、受保护或应用不支持。" }
            }
            if action == "apps" {
                guard let entries = result["apps"] as? [[String: Any]] else {
                    apps = []; appsMessage = "请更新并重启 Mac 服务"; return false
                }
                apps = entries.compactMap { item in
                    guard let pid = item["pid"] as? Int, let bundle = item["bundle"] as? String,
                          let name = item["name"] as? String else { return nil }
                    let icon = (item["icon"] as? String).flatMap { Data(base64Encoded: $0) }.flatMap { UIImage(data: $0) }
                    return MacApp(pid: pid, bundle: bundle, name: name, active: item["active"] as? Bool ?? false, icon: icon)
                }
                appsMessage = apps.isEmpty ? "Mac 当前没有可切换的应用" : ""
            }
            if action == "quit_app" {
                guard let state = result["state"] as? String, let app,
                      state == "closed" || state == "requested" else {
                    status = result["error"] as? String ?? "无法确认退出结果"
                    lastProblem = status; showToast(status, failed: true); return false
                }
                quitResult = state == "closed" ? "\(app.name) 已退出。" : "已向 \(app.name) 发送退出请求。请检查 Mac 是否有保存提示，并确认应用是否退出。"
            }
            status = "已连接"
            if !silent { lastProblem = nil }
            return true
        } catch {
            status = "连接失败：\(error.localizedDescription)"
            lastProblem = status
            if !silent { showToast(status, failed: true) }
            return false
        }
    }

    func startApps() {
        guard appsTask == nil else { return }
        appsTask = Task {
            while !Task.isCancelled {
                if !busy && dragging == nil {
                    if !(await send("apps")) { apps = []; appsMessage = status == "已连接" ? appsMessage : "连接 Mac 后显示应用" }
                }
                try? await Task.sleep(nanoseconds: 4_000_000_000)
            }
        }
    }
    func stopApps() { appsTask?.cancel(); appsTask = nil }
    func activate(_ app: MacApp) async {
        if dragging != nil { await endDrag() }
        switchingApp = app.pid; defer { switchingApp = nil }
        guard await send("activate_app", app: app) else { return }
        _ = await send("apps")
    }
    func quitCurrent(_ app: MacApp) async -> String {
        if dragging != nil { await endDrag() }
        guard await send("quit_app", app: app) else {
            return "未能确认退出结果：\(lastProblem ?? status)\n请先查看 Mac，再决定是否重试。"
        }
        let result = quitResult
        _ = await send("apps")
        return result
    }

    func finishInteraction() async {
        pendingX = 0; pendingY = 0; pendingScroll = 0
        await endDrag()
    }
    func setPreview(_ enabled: Bool) {
        previewEnabled = enabled
        previewTask?.cancel(); previewTask = nil
        guard enabled else { appName = "预览已关闭"; preview = ""; return }
        previewTask = Task {
            while !Task.isCancelled {
                if !busy { _ = await send("snapshot") }
                try? await Task.sleep(nanoseconds: 2_500_000_000)
            }
        }
    }
    func togglePreview() { setPreview(!previewEnabled) }
}

struct ContentView: View {
    @StateObject private var voice = VoiceInput()
    @StateObject private var mac = MacConnection()
    @AppStorage("autoInput") private var autoInput = false
    @State private var pressing = false
    @State private var trackpadMode = false
    @AppStorage("showScrollBar") private var showScrollBar = true
    @State private var showSettings = false
    @State private var showScanner = false
    @State private var testingConnection = false
    @State private var showConnectionInfo = false
    @State private var showQuitConfirmation = false
    @State private var showQuitResult = false
    @State private var quitTarget: MacApp?
    @State private var quitMessage = ""
    @State private var preventAutoOnRelease = false
    @State private var keepCandidate = false
    @State private var keepCandidateSince = Date.distantPast
    @State private var appsCollapsed = false
    @ScaledMetric private var appNameSize: CGFloat = 11
    @State private var trackLast = CGSize.zero
    @State private var trackMoved = false
    @State private var trackTouch: CGPoint? = nil
    @State private var trackDownAt = Date.distantPast
    @State private var virtualPointer: CGPoint? = nil
    @State private var pointerFailed = false
    @State private var message = ""
    @State private var scrollTouchY: CGFloat? = nil
    @State private var scrollLastY: CGFloat = 0
    @State private var scrollRemainder: CGFloat = 0
    private enum InputField: Hashable { case text, address, code }
    @FocusState private var focusedField: InputField?
    @Environment(\.scenePhase) private var scenePhase
    private let cream = Color(red: 0.91, green: 0.89, blue: 0.83)

    var body: some View {
        ZStack(alignment: .bottom) {
            ScrollView {
                VStack(spacing: 14) {
                    header
                    inputPanel
                    appList
                    controlArea
                }
                .frame(maxWidth: 520)
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            if let toast = mac.toast {
                HStack(spacing: 7) {
                    Image(systemName: mac.toastFailed ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .font(.caption)
                    Text(toast).font(.caption.weight(.semibold)).lineLimit(2)
                }
                .foregroundStyle(mac.toastFailed ? Color(red: 1.0, green: 0.62, blue: 0.56) : cream)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(.black.opacity(0.88), in: Capsule())
                .overlay(Capsule().stroke(mac.toastFailed ? Color.red.opacity(0.5) : cream.opacity(0.4), lineWidth: 1.4))
                .shadow(color: .black.opacity(0.35), radius: 12, y: 4)
                .padding(.horizontal, 18)
                .padding(.bottom, 76)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .allowsHitTesting(false)
            }
        }
        .animation(.easeOut(duration: 0.2), value: mac.toast)
        .preferredColorScheme(.dark)
        .background(pageBackground.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            modeBar
                .padding(.horizontal, 18)
                .padding(.top, 6)
                .padding(.bottom, 6)
        }
        .sheet(isPresented: $showSettings) { settingsSheet }
        .confirmationDialog("退出当前应用？", isPresented: $showQuitConfirmation, titleVisibility: .visible) {
            if let target = quitTarget {
                Button("退出 \(target.name)", role: .destructive) {
                    Task { quitMessage = await mac.quitCurrent(target); showQuitResult = true }
                }
            }
            Button("取消", role: .cancel) { }
        } message: { Text("将请求 Mac 正常退出该应用。若有未保存内容，请在 Mac 上处理保存提示。") }
        .alert("退出结果", isPresented: $showQuitResult) { Button("知道了", role: .cancel) { } } message: { Text(quitMessage) }
        .onAppear {
            if !mac.address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !mac.token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Task { _ = await mac.send("ping") }
            }
            voice.onFinal = {
                if voice.suppressAutomaticInput { message = "已保留文字，未自动输入" }
                else if autoInput { Task { await sendText() } }
                else { message = "识别完成，可手动输入 Mac" }
            }
            mac.startApps()
        }
        .onChange(of: scenePhase) { phase in
            if phase != .active { voice.cancel(); mac.stopApps(); Task { await mac.finishInteraction() }; if mac.previewEnabled { mac.togglePreview() } }
            else { mac.startApps() }
        }
    }
    private let pageBackground = Color(red: 0.055, green: 0.065, blue: 0.09)
    private let panelColor = Color(red: 0.095, green: 0.105, blue: 0.14)
    private let borderColor = Color.white.opacity(0.22)

    private var header: some View {
        HStack(spacing: 10) {
            Button { focusedField = nil; showSettings = true } label: {
                Image(systemName: "gearshape.fill").font(.system(size: 18, weight: .semibold))
                    .frame(width: 42, height: 42)
                    .background(panelColor, in: RoundedRectangle(cornerRadius: 13))
                    .overlay(RoundedRectangle(cornerRadius: 13).stroke(borderColor, lineWidth: 1.6))
            }.accessibilityLabel("连接与输入设置")
            Text("VIBE PHONE").font(.system(size: 14, weight: .bold)).tracking(1.5)
            Spacer(minLength: 4)
            Button { if mac.lastProblem == nil && mac.status == "已连接" { showSettings = true } else { showConnectionInfo = true } } label: {
                HStack(spacing: 6) {
                    Circle().fill(mac.status == "已连接" && mac.lastProblem == nil ? Color.green : Color.orange).frame(width: 7, height: 7)
                    Text(mac.status == "已连接" && mac.lastProblem == nil ? "已连接" : "查看状态").font(.caption.weight(.semibold)).lineLimit(1)
                }
                .foregroundStyle(mac.status == "已连接" && mac.lastProblem == nil ? Color.green : Color.orange)
                .padding(.horizontal, 10).padding(.vertical, 8)
                .background(mac.status == "已连接" && mac.lastProblem == nil ? Color.green.opacity(0.14) : Color.orange.opacity(0.14), in: Capsule())
                .overlay(Capsule().stroke(mac.status == "已连接" && mac.lastProblem == nil ? Color.green.opacity(0.48) : Color.orange.opacity(0.52), lineWidth: 1.4))
            }.accessibilityLabel(mac.status == "已连接" && mac.lastProblem == nil ? "已连接，打开设置" : "连接或控制异常，查看详情")
        }.foregroundStyle(.white.opacity(0.9))
        .alert("连接或控制异常", isPresented: $showConnectionInfo) {
            Button("重试连接") { Task { _ = await mac.send("ping") } }
            Button("连接设置") { showSettings = true }
            Button("关闭", role: .cancel) { }
        } message: { Text("\(mac.lastProblem ?? mac.status)\n\n请检查 Mac 服务是否运行、手机和 Mac 是否在同一网络；如反复提示权限问题，请在 Mac「隐私与安全性 → 辅助功能 / 自动化」中确认授权。") }
    }

    private var inputPanel: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(message.isEmpty ? voice.status : message)
                    .font(.caption).foregroundStyle(.white.opacity(0.8)).lineLimit(2)
                Spacer(minLength: 4)
                Text(autoInput ? "自动输入" : "手动输入")
                    .font(.caption2.weight(.semibold)).foregroundStyle(cream.opacity(0.65))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(cream.opacity(0.08), in: Capsule())
                    .overlay(Capsule().stroke(cream.opacity(0.28), lineWidth: 1))
                    .fixedSize()
            }
            if voice.recording {
                ProgressView(value: min(Double(voice.audioLevel) * 8, 1)).tint(.green).accessibilityLabel("麦克风输入电平")
            }
            ZStack(alignment: .topLeading) {
                if voice.text.isEmpty {
                    Text("键盘输入 / 语音识别结果…")
                        .font(.subheadline).foregroundStyle(.white.opacity(0.45))
                        .padding(.horizontal, 9).padding(.vertical, 11).allowsHitTesting(false)
                }
                TextEditor(text: $voice.text).focused($focusedField, equals: .text)
                    .scrollContentBackground(.hidden).foregroundStyle(.white)
                    .font(.subheadline)
                    .safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: 42) }
                    .frame(height: 96)
            }
            .overlay(alignment: .bottomTrailing) {
                HStack(spacing: 4) {
                    Button { focusedField = focusedField == .text ? nil : .text } label: {
                        Image(systemName: focusedField == .text ? "keyboard.chevron.compact.down" : "keyboard")
                            .font(.system(size: 17, weight: .medium))
                            .frame(width: 44, height: 44).foregroundStyle(.white.opacity(0.8))
                    }
                    .accessibilityLabel(focusedField == .text ? "收起键盘" : "键盘输入")
                    Button { focusedField = nil; Task { await sendText() } } label: {
                        Image(systemName: "arrow.up").font(.system(size: 15, weight: .bold))
                            .frame(width: 34, height: 34)
                            .background(cream, in: Circle()).foregroundStyle(.black)
                            .frame(width: 44, height: 44)
                    }
                    .disabled(voice.recording || voice.processing || mac.busy || voice.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .opacity(voice.recording || voice.processing || mac.busy || voice.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.35 : 1)
                    .accessibilityLabel("输入文字到 Mac")
                }
                .background(panelColor.opacity(0.96), in: Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 1.2))
                .padding(.trailing, 3).padding(.bottom, 2)
            }
        }
        .padding(12)
        .background(panelColor.opacity(0.6), in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(borderColor, lineWidth: 1.6))
    }

    private var modeBar: some View {
        HStack(spacing: 4) {
            modeButton("语音输入", icon: "mic.fill", selected: !trackpadMode) {
                guard trackpadMode else { return }
                UISelectionFeedbackGenerator().selectionChanged()
                focusedField = nil; trackpadMode = false
                Task { await mac.finishInteraction() }
            }
            modeButton("触控板", icon: "cursorarrow", selected: trackpadMode) {
                guard !trackpadMode else { return }
                UISelectionFeedbackGenerator().selectionChanged()
                focusedField = nil; trackpadMode = true
                Task { await mac.finishInteraction() }
            }
        }
        .padding(3)
        .background {
            Capsule().fill(.ultraThinMaterial)
                .overlay(Capsule().fill(panelColor.opacity(0.55)))
        }
        .overlay(Capsule().stroke(Color.white.opacity(0.22), lineWidth: 1.6))
        .clipShape(Capsule())
        .shadow(color: .black.opacity(0.24), radius: 12, y: 5)
        .frame(maxWidth: 300)
        .frame(maxWidth: .infinity)
        .animation(.easeInOut(duration: 0.16), value: trackpadMode)
        .disabled(voice.recording || voice.processing)
    }

    private var controlArea: some View {
        VStack(spacing: 10) {
            GeometryReader { geometry in
                let fullWidth = geometry.size.width
                let avail = fullWidth - (showScrollBar ? 76 : 0)
                ZStack {
                    if trackpadMode {
                        HStack {
                            Spacer(minLength: 0)
                            trackpadModule.frame(width: fullWidth, height: 284)
                            Spacer(minLength: 0)
                        }
                    } else {
                        HStack(spacing: 12) {
                            Spacer(minLength: 0)
                            let side = min(296, max(190, avail))
                            voiceWheel.frame(width: side, height: side)
                            if showScrollBar { scrollControl }
                            Spacer(minLength: 0)
                        }
                    }
                    if trackpadMode && showScrollBar {
                        scrollControl
                            .padding(.trailing, 10)
                            .offset(y: -23)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }.frame(height: 300)
            if trackpadMode {
                Text(mac.dragging == nil ? "滑动移动 · 轻点单击 · 按住鼠标键拖动" : "\(mac.dragging == "left" ? "左键" : "右键")拖动中 · 松开按钮结束")
                    .font(.caption2).foregroundStyle(cream.opacity(0.65))
            } else {
                Text("回车会向 Mac 发送 Enter，部分应用可能直接提交")
                    .font(.caption2).foregroundStyle(cream.opacity(0.6)).lineLimit(1).minimumScaleFactor(0.8)
            }
        }
        .animation(.easeOut(duration: 0.2), value: showScrollBar)
        .animation(.easeOut(duration: 0.2), value: trackpadMode)
    }

    private var voiceWheel: some View {
        GeometryReader { bounds in
          let size = min(bounds.size.width, bounds.size.height)
          ZStack {
            wheelSegment("取消", subtitle: "ESC", action: "escape", start: -126, end: -54)
            wheelSegment("删除", subtitle: "⌫", action: "backspace", start: -54, end: 6)
            wheelSegment("Tab", subtitle: "⇥", action: "tab", start: 6, end: 60, paired: true)
            wheelSegment("回车", subtitle: "ENTER", action: "enter", start: 60, end: 126, paired: true)
            wheelSegment("搜索", subtitle: "⌘ 空格", action: "search", start: 126, end: 180)
            wheelSegment("撤销", subtitle: "⌘ Z", action: "undo", start: 180, end: 234)
            Circle().fill(LinearGradient(colors: [Color(red: 0.98, green: 0.96, blue: 0.90), cream], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: size * 0.48, height: size * 0.48)
                .overlay(Circle().stroke(.white.opacity(0.45), lineWidth: 1.2))
                .shadow(color: cream.opacity(0.14), radius: 14, y: 3)
                .overlay {
                    VStack(spacing: 5) {
                        Image(systemName: voice.recording ? "waveform" : "mic.fill").font(.title2)
                        Text(voice.recording ? "松开结束" : "按住说话").font(.caption.bold())
                    }.foregroundStyle(Color.black.opacity(0.88))
                }
                .contentShape(Circle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if !pressing {
                            focusedField = nil; message = ""
                            pressing = true; preventAutoOnRelease = false; keepCandidate = false
                            keepCandidateSince = Date(); voice.press()
                        }
                        let dy = value.translation.height
                        let target = dy < (preventAutoOnRelease ? -35 : -65)
                        if target != keepCandidate {
                            keepCandidate = target
                            keepCandidateSince = Date()
                        } else if target != preventAutoOnRelease && Date().timeIntervalSince(keepCandidateSince) >= 0.25 {
                            preventAutoOnRelease = target
                            if target { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
                        }
                    }
                    .onEnded { _ in
                        let keepDraft = preventAutoOnRelease
                        pressing = false; preventAutoOnRelease = false; keepCandidate = false
                        voice.release(suppressAuto: keepDraft)
                    })
                .accessibilityLabel("按住说话，松开结束")
                .accessibilityAddTraits(.isButton)
            if pressing {
                Text(preventAutoOnRelease ? "松开后保留文字" : (autoInput ? "上滑保留文字 · 不自动输入" : "松开后保留文字，点 ↑ 发送"))
                    .font(.caption2.bold()).foregroundStyle(preventAutoOnRelease ? .yellow : .white)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(.black.opacity(0.85), in: Capsule())
                    .offset(y: -size * 0.46).allowsHitTesting(false)
            }
          }.frame(width: size, height: size)
        }
    }
    private var appList: some View {
      VStack(alignment: .leading, spacing: 10) {
        ScrollViewReader { proxy in
          HStack(spacing: 8) {
            Button { withAnimation(.easeOut(duration: 0.16)) { appsCollapsed.toggle() } } label: {
                Image(systemName: "chevron.down")
                    .font(.caption2.bold())
                    .rotationEffect(.degrees(appsCollapsed ? -90 : 0))
                    .foregroundStyle(cream.opacity(0.6))
                    .frame(width: 18, height: 28)
            }
            .accessibilityLabel(appsCollapsed ? "展开应用列表" : "收起应用列表")
            Text(mac.switchingApp != nil ? "正在切换应用…" : "当前：\(mac.apps.first(where: { $0.active })?.name ?? "未获取")")
                .font(.caption.weight(.medium)).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
            Spacer(minLength: 0)
            if let active = mac.apps.first(where: { $0.active }) {
                if mac.apps.first?.id != active.id {
                    Button {
                        withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(active.id, anchor: .center) }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "scope").font(.system(size: 9, weight: .bold))
                            Text("显示当前")
                        }
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.green)
                        .frame(minHeight: 26)
                        .padding(.horizontal, 7)
                        .background(Color.green.opacity(0.16), in: Capsule())
                        .overlay(Capsule().stroke(Color.green.opacity(0.45), lineWidth: 1.2))
                    }
                    .disabled(mac.busy)
                }
                Button {
                    focusedField = nil; quitTarget = active; showQuitConfirmation = true
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "power").font(.system(size: 9, weight: .bold))
                        Text("退出当前")
                    }
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color(red: 1.0, green: 0.48, blue: 0.45))
                    .frame(minHeight: 26)
                    .padding(.horizontal, 7)
                    .background(Color.red.opacity(0.18), in: Capsule())
                    .overlay(Capsule().stroke(Color.red.opacity(0.5), lineWidth: 1.2))
                }
                .disabled(mac.busy)
            }
            Button {
                UISelectionFeedbackGenerator().selectionChanged()
                withAnimation(.easeOut(duration: 0.2)) { showScrollBar.toggle() }
                mac.showToast(showScrollBar ? "已显示滚动条" : "已隐藏滚动条，可在设置中恢复", duration: 1.6)
            } label: {
                ZStack {
                    Image(systemName: "arrow.up.and.down").font(.system(size: 11, weight: .semibold))
                    if !showScrollBar {
                        Rectangle().fill(cream.opacity(0.75)).frame(width: 1, height: 14).rotationEffect(.degrees(-45))
                    }
                }
                .foregroundStyle(showScrollBar ? cream : Color.white.opacity(0.45))
                .frame(width: 26, height: 26)
                .background(panelColor, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(showScrollBar ? cream.opacity(0.3) : borderColor, lineWidth: 1.2))
                .frame(width: 32, height: 32)
            }
            .disabled(voice.recording || voice.processing)
            .accessibilityLabel(showScrollBar ? "隐藏竖向滚动条" : "显示竖向滚动条")
          }
          if !appsCollapsed {
            ScrollView(.horizontal, showsIndicators: false) {
              HStack(spacing: 8) {
                  if mac.apps.isEmpty {
                      Text(mac.appsMessage).font(.caption).foregroundStyle(.white.opacity(0.6))
                          .frame(height: 84, alignment: .leading)
                  }
                  ForEach(mac.apps) { app in
                      appTile(app)
                  }
              }
            }.frame(maxWidth: .infinity, alignment: .leading)
          }
        }
      }
      .padding(12)
      .background(panelColor.opacity(0.6), in: RoundedRectangle(cornerRadius: 18))
      .overlay(RoundedRectangle(cornerRadius: 18).stroke(borderColor))
    }
    private func appTile(_ app: MacApp) -> some View {
        Button {
            focusedField = nil
            Task {
                await mac.activate(app)
                if mac.status == "已连接" { mac.showToast("已切换到 \(app.name)，请选中 Mac 输入位置", duration: 1.8) }
            }
        } label: {
            VStack(spacing: 5) {
                if let icon = app.icon {
                    Image(uiImage: icon).resizable().interpolation(.high).frame(width: 36, height: 36)
                } else {
                    Image(systemName: "app.fill").font(.system(size: 30)).frame(width: 36, height: 36)
                }
                Text(app.name).font(.system(size: appNameSize, weight: .semibold))
                    .lineLimit(2).multilineTextAlignment(.center)
                    .frame(height: 26, alignment: .top).padding(.horizontal, 3)
            }
            .foregroundStyle(.white.opacity(app.active ? 1 : 0.78))
            .frame(width: 80, height: 84)
            .background(app.active ? cream.opacity(0.16) : Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 15))
            .overlay(RoundedRectangle(cornerRadius: 15).stroke(app.active ? cream.opacity(0.6) : .white.opacity(0.2), lineWidth: 1.4))
        }
        .disabled(mac.busy)
        .accessibilityLabel("\(app.name)\(app.active ? "，当前应用" : "")")
    }
    private var settingsSheet: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 8) {
                        Image(systemName: "lock.shield").font(.caption.bold())
                        Text("连接未加密（HTTP），仅限可信局域网。连接码可在 Mac 面板自定义，勿输入密码，用完请关闭 Mac 服务。")
                            .font(.caption).lineSpacing(4)
                    }
                    .foregroundStyle(Color(red: 1.0, green: 0.84, blue: 0.58))
                    .padding(10)
                    .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.orange.opacity(0.32), lineWidth: 0.8))
                } header: { Text("安全提醒").foregroundStyle(cream.opacity(0.65)) }
                .listRowBackground(panelColor.opacity(0.6))
                Section {
                    TextField("http://192.168.x.x:8765", text: $mac.address)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    SecureField("连接码", text: $mac.token).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button {
                        testConnection()
                    } label: {
                        HStack(spacing: 8) {
                            if testingConnection {
                                ProgressView().tint(.black)
                            } else {
                                Image(systemName: "antenna.radiowaves.left.and.right")
                            }
                            Text(testingConnection ? "正在测试连接…" : "测试连接")
                                .font(.system(size: 16, weight: .bold))
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .foregroundStyle(Color.black)
                        .background(cream, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(testingConnection)
                    .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 4, trailing: 12))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)

                    Button {
                        showScanner = true
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "qrcode.viewfinder")
                            Text("扫码填入地址和连接码")
                                .font(.system(size: 15, weight: .bold))
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .foregroundStyle(cream)
                        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(cream.opacity(0.55), lineWidth: 1.2))
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 8, trailing: 12))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)

                    if mac.status != "已连接" && mac.status != "未连接" {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill").font(.caption2)
                            Text(mac.status).font(.caption).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(Color.orange.opacity(0.92))
                    }
                } header: { connectionHeader } 
                .listRowBackground(panelColor.opacity(0.6))
                Section {
                    Toggle("识别完成后自动输入 Mac", isOn: $autoInput)
                    Text(autoInput
                         ? "开启时：按住说话后向上滑动，可仅对本次识别保留文字、不发送到 Mac；回车始终单独操作。"
                         : "关闭时：松开即保留文字，需手动点输入框右下角 ↑ 发送到 Mac；回车始终单独操作。")
                        .font(.caption).foregroundStyle(.secondary)
                } header: { Text("语音输入").foregroundStyle(cream.opacity(0.65)) }
                .listRowBackground(panelColor.opacity(0.6))
                Section {
                    Toggle("显示竖向滚动条", isOn: $showScrollBar)
                    Text("语音输入与触控板模式下常驻控制区右侧，上下滑动滚动 Mac 页面；关闭后完全隐藏，主控件居中放大。")
                        .font(.caption).foregroundStyle(.secondary)
                } header: { Text("控制区").foregroundStyle(cream.opacity(0.65)) }
                .listRowBackground(panelColor.opacity(0.6))
                Section {
                    Toggle("开启 Mac 状态预览", isOn: $mac.previewEnabled)
                        .onChange(of: mac.previewEnabled) { enabled in mac.setPreview(enabled) }
                    Text("每 2.5 秒读取一次前台应用与可识别的普通焦点文本控件；非屏幕直播，不保证所有应用都支持。")
                        .font(.caption).foregroundStyle(.secondary)
                    if mac.previewEnabled {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(mac.appName).font(.caption2.bold()).foregroundStyle(cream.opacity(0.7))
                            Text(mac.preview).font(.caption).foregroundStyle(.secondary).lineLimit(6)
                        }
                        .padding(10)
                        .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 10))
                    }
                } header: { Text("Mac 状态预览").foregroundStyle(cream.opacity(0.65)) }
                .listRowBackground(panelColor.opacity(0.6))
                Section {
                    HStack(spacing: 6) {
                        Spacer()
                        Image(systemName: "person.crop.circle").font(.caption2)
                        Text("Vibe Phone · Coding Phone · by Ailler").font(.caption)
                        Spacer()
                    }
                    .foregroundStyle(cream.opacity(0.7))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            }
            .scrollContentBackground(.hidden)
            .background(pageBackground)
            .listRowBackground(panelColor.opacity(0.6))
            .foregroundStyle(.white)
            .tint(cream)
            .preferredColorScheme(.dark)
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { showSettings = false } } }
        }
        .sheet(isPresented: $showScanner) { scannerSheet }
    }

    private var connectionHeader: some View {
        let connected = mac.status == "已连接"
        return HStack {
            Text("连接 Mac")
            Spacer()
            HStack(spacing: 5) {
                Circle()
                    .fill(connected ? Color.green : cream.opacity(0.45))
                    .frame(width: 6, height: 6)
                Text(connected ? "已连接" : (testingConnection ? "连接中…" : "未连接"))
                    .font(.caption2.bold())
            }
            .foregroundStyle(connected ? Color(red: 0.56, green: 0.84, blue: 0.6) : Color.white.opacity(0.55))
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(connected ? Color.green.opacity(0.14) : Color.white.opacity(0.07), in: Capsule())
        }
        .textCase(nil)
        .foregroundStyle(cream.opacity(0.65))
    }

    private func testConnection(successToast: String? = nil) {
        guard !testingConnection else { return }
        testingConnection = true
        Task {
            defer { testingConnection = false }
            for _ in 0..<25 {
                if !mac.busy { break }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            if await mac.send("ping") {
                mac.showToast(successToast ?? "连接成功", failed: false, duration: 1.6)
            }
        }
    }

    private var scannerSheet: some View {
        ZStack {
            QRScannerView(onFound: { value in handleScannedCode(value) }, onUnavailable: {
                showScanner = false
                mac.showToast("无法使用相机，请在系统设置中允许 Vibe Phone 访问相机", failed: true, duration: 2.4)
            })
            .ignoresSafeArea()

            VStack {
                HStack {
                    Text("扫描 Mac 面板二维码")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Spacer()
                    Button("取消") { showScanner = false }
                        .font(.subheadline.bold())
                        .foregroundStyle(.black)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(cream, in: Capsule())
                }
                .padding(.horizontal, 20)
                .padding(.top, 18)
                Spacer()
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(cream.opacity(0.9), lineWidth: 3)
                    .frame(width: 236, height: 236)
                    .shadow(color: .black.opacity(0.35), radius: 10)
                Spacer()
                Text("将二维码放入框内，识别后自动填入服务地址和连接码")
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(.horizontal, 36)
                    .padding(.bottom, 40)
            }
        }
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }

    private func handleScannedCode(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: text),
              let host = components.host, !host.isEmpty else {
            showScanner = false
            mac.showToast("二维码内容无效，请扫描 Mac 面板上的连接二维码", failed: true, duration: 2.2)
            return
        }
        let scheme = components.scheme?.lowercased() == "https" ? "https" : "http"
        var base = "\(scheme)://\(host)"
        if let port = components.port { base += ":\(port)" }
        mac.address = base
        if let fragment = components.fragment, !fragment.isEmpty { mac.token = fragment }
        showScanner = false
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        testConnection(successToast: "扫码成功，已连接 Mac")
    }
    private func modeButton(_ title: String, icon: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.subheadline.bold())
                .frame(maxWidth: .infinity).frame(height: 44)
                .foregroundStyle(selected ? Color.black : Color.white.opacity(0.8))
                .background(selected ? cream : .clear, in: Capsule())
        }
    }
    private var trackpadModule: some View {
        GeometryReader { bounds in
            let width = bounds.size.width
            let surfaceHeight = max(100, bounds.size.height - 46)
            let pointer = virtualPointer ?? CGPoint(x: width / 2, y: surfaceHeight / 2)
            VStack(spacing: 0) {
                ZStack {
                    LinearGradient(colors: [Color(red: 0.14, green: 0.16, blue: 0.21),
                                            Color(red: 0.09, green: 0.11, blue: 0.15),
                                            Color(red: 0.07, green: 0.085, blue: 0.12)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    GrainOverlay()
                    if let touch = trackTouch {
                        Ellipse()
                            .fill(RadialGradient(colors: [cream.opacity(0.10), .clear],
                                                 center: .center, startRadius: 0, endRadius: 75))
                            .frame(width: 150, height: 36)
                            .rotationEffect(.degrees(-30))
                            .position(x: touch.x - 18, y: touch.y - 18)
                            .allowsHitTesting(false)
                        Circle()
                            .fill(RadialGradient(colors: [.black.opacity(0.28), .clear],
                                                 center: .center, startRadius: 0, endRadius: 24))
                            .frame(width: 48, height: 48)
                            .position(touch)
                            .allowsHitTesting(false)
                    }
                    Circle()
                        .fill(pointerFailed ? Color.red : cream)
                        .frame(width: 9, height: 9)
                        .shadow(color: pointerFailed ? Color.red.opacity(0.55) : cream.opacity(0.4), radius: 5)
                        .position(pointer)
                        .allowsHitTesting(false)
                    Circle()
                        .fill(mac.dragging != nil ? Color.orange : (pointerFailed ? Color.red : cream))
                        .frame(width: 5, height: 5)
                        .shadow(color: (mac.dragging != nil ? Color.orange : (pointerFailed ? Color.red : cream)).opacity(0.7), radius: 4)
                        .position(x: width - 16, y: 15)
                        .allowsHitTesting(false)
                }
                .frame(height: surfaceHeight)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        focusedField = nil
                        if trackDownAt == .distantPast { trackDownAt = Date() }
                        trackTouch = value.location
                        let dx = value.translation.width - trackLast.width
                        let dy = value.translation.height - trackLast.height
                        trackLast = value.translation
                        let threshold: CGFloat = trackMoved ? 6 : 10
                        if !trackMoved && hypot(value.translation.width, value.translation.height) >= threshold {
                            trackMoved = true
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        }
                        if trackMoved {
                            moveVirtual(dx: dx, dy: dy, width: width, height: surfaceHeight)
                            mac.queueMove(dx: Double(dx) * 1.5, dy: Double(dy) * 1.5)
                        }
                    }
                    .onEnded { _ in
                        let duration = Date().timeIntervalSince(trackDownAt)
                        let tap = !trackMoved && duration < 0.25
                        trackLast = .zero; trackMoved = false; trackDownAt = .distantPast
                        withAnimation(.easeOut(duration: 0.25)) { trackTouch = nil }
                        if tap && mac.dragging == nil { Task { await mac.click("left") } }
                    })
                TrackpadKeyPair(
                    dragging: mac.dragging,
                    failed: mac.toastFailed && mac.toast != nil,
                    shortAction: { button in Task { await mac.click(button) } },
                    pressAction: { button in await mac.startDrag(button) },
                    dragDelta: { delta in
                        moveVirtual(dx: delta.width, dy: delta.height, width: width, height: surfaceHeight)
                        mac.queueMove(dx: Double(delta.width) * 1.5, dy: Double(delta.height) * 1.5)
                    },
                    releaseAction: { button in if mac.dragging == button { await mac.endDrag() } }
                )
            }
            .clipShape(RoundedRectangle(cornerRadius: 26))
            .overlay(RoundedRectangle(cornerRadius: 26).stroke(Color.white.opacity(0.16), lineWidth: 1.8))
            .overlay(RoundedRectangle(cornerRadius: 26).stroke(Color.white.opacity(0.22), lineWidth: 1).padding(1.2))
            .shadow(color: .black.opacity(0.4), radius: 16, y: 8)
            .onChange(of: mac.lastProblem) { problem in pointerFailed = problem != nil }
            .accessibilityLabel("触控板，滑动移动鼠标，轻点单击")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { Task { await mac.click("left") } }
        }
    }
    private func moveVirtual(dx: CGFloat, dy: CGFloat, width: CGFloat, height: CGFloat) {
        guard !pointerFailed else { return }
        let base = virtualPointer ?? CGPoint(x: width / 2, y: height / 2)
        let raw = CGPoint(x: base.x + dx * 1.5, y: base.y + dy * 1.5)
        let clamped = CGPoint(x: min(width - 8, max(8, raw.x)), y: min(height - 8, max(8, raw.y)))
        let hitEdge = clamped.x != raw.x || clamped.y != raw.y
        if hitEdge {
            let rebound = CGPoint(x: min(width - 14, max(14, clamped.x - (raw.x - clamped.x) * 0.15)),
                                  y: min(height - 14, max(14, clamped.y - (raw.y - clamped.y) * 0.15)))
            withAnimation(.easeOut(duration: 0.12)) { virtualPointer = rebound }
        } else {
            virtualPointer = clamped
        }
    }
    private var scrollControl: some View {
        VStack(spacing: 5) {
            Image(systemName: "chevron.up").font(.caption2.bold())
            ZStack {
                Capsule().fill(Color(red: 0.70, green: 0.70, blue: 0.67)).frame(width: 48, height: 176)
                    .overlay {
                        if let position = scrollTouchY {
                            GeometryReader { bounds in
                                Capsule().fill(
                                    RadialGradient(colors: [.white, Color(red: 0.10, green: 0.85, blue: 0.32).opacity(0.95), .clear],
                                                   center: UnitPoint(x: 0.5, y: min(1, max(0, position / bounds.size.height))),
                                                   startRadius: 0, endRadius: 65)
                                )
                            }.frame(width: 48, height: 176)
                        }
                    }
                    .shadow(color: scrollTouchY == nil ? .black.opacity(0.15) : .green.opacity(0.35), radius: 8)
            }
            .frame(width: 56, height: 176)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { value in
                    focusedField = nil
                    let delta = value.translation.height - scrollLastY
                    scrollLastY = value.translation.height
                    scrollTouchY = max(0, min(176, value.location.y))
                    scrollRemainder += delta
                    let steps = Int(scrollRemainder / 12)
                    if steps != 0 {
                        scrollRemainder -= CGFloat(steps) * 12
                        mac.queueScroll(-steps)
                    }
                }
                .onEnded { _ in
                    scrollLastY = 0; scrollRemainder = 0
                    withAnimation(.easeOut(duration: 0.3)) { scrollTouchY = nil }
                })
            Image(systemName: "chevron.down").font(.caption2.bold())
        }.foregroundStyle(.white.opacity(0.65))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Mac 页面滚动")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: mac.queueScroll(-3)
                case .decrement: mac.queueScroll(3)
                @unknown default: break
                }
            }
    }
    private func wheelSegment(_ title: String, subtitle: String, action: String, start: Double, end: Double, paired: Bool = false) -> some View {
        let segment = WheelSegment(start: start, end: end)
        let angle = (start + end) / 2 * .pi / 180
        return Button {
            focusedField = nil
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            Task {
                if await mac.send(action) {
                    mac.showToast(action == "search" ? "已打开 Mac 聚焦搜索" : "已发送 \(title)", failed: false, duration: 1.2)
                }
            }
        } label: {
            segment.fill(LinearGradient(colors: paired
                ? [cream.opacity(0.32), cream.opacity(0.16)]
                : [Color.white.opacity(0.10), Color.white.opacity(0.035)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(segment.stroke(paired ? cream.opacity(0.6) : Color.white.opacity(0.14), lineWidth: paired ? 1.5 : 1.1))
                .overlay {
                    GeometryReader { bounds in
                        let radius = min(bounds.size.width, bounds.size.height) * 0.375
                        VStack(spacing: 2) {
                            Text(title).font(.caption.bold())
                            Text(subtitle).font(.caption2)
                        }
                        .foregroundStyle(paired ? cream : Color.white.opacity(0.9))
                        .position(x: bounds.size.width / 2 + radius * cos(angle),
                                  y: bounds.size.height / 2 + radius * sin(angle))
                    }.allowsHitTesting(false)
                }
                .contentShape(segment)
        }
        .buttonStyle(WheelPressStyle())
        .accessibilityLabel("\(title)，\(subtitle)")
        .disabled(voice.recording || voice.processing)
    }
    private func sendText() async {
        let value = voice.text
        guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { message = "请先输入或听写文字"; return }
        if await mac.send("text", text: value) {
            if voice.text == value { voice.text = "" }
            message = "已发送粘贴指令，请在 Mac 上确认。"
            mac.showToast("已发送到 Mac，请在 Mac 上确认", duration: 2.0)
        } else {
            message = "未确认输入成功，文字已保留。请先检查 Mac 后再重试。"
            if mac.lastProblem == nil { mac.showToast(message, failed: true) }
        }
    }
}
