import AppKit
import Foundation

func output(_ object: [String: Any]) {
    guard let data = try? JSONSerialization.data(withJSONObject: object),
          let text = String(data: data, encoding: .utf8) else { exit(1) }
    print(text)
}

let workspace = NSWorkspace.shared
let apps = workspace.runningApplications.filter { $0.activationPolicy == .regular && !$0.isTerminated && $0.bundleIdentifier != nil }
let protectedBundles: Set<String> = ["com.apple.finder", "com.apple.Terminal"]
if CommandLine.arguments.count == 4 && CommandLine.arguments[1] == "quit",
   let pid = Int32(CommandLine.arguments[2]) {
    let bundle = CommandLine.arguments[3]
    guard !protectedBundles.contains(bundle) else {
        output(["error": "为保持 Mac 桌面和连接服务运行，不能从这里退出访达或终端"]); exit(1)
    }
    guard let app = apps.first(where: { $0.processIdentifier == pid && $0.bundleIdentifier == bundle }) else {
        output(["error": "应用已退出或列表已过期，请刷新后重试"]); exit(1)
    }
    guard workspace.frontmostApplication?.processIdentifier == pid else {
        output(["error": "Mac 当前应用已变化，请确认后重新操作"]); exit(1)
    }
    guard app.terminate() else {
        output(["error": "Mac 未接受退出请求，请在 Mac 上检查该应用"]); exit(1)
    }
    let deadline = Date(timeIntervalSinceNow: 2)
    while !app.isTerminated && Date() < deadline {
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
    }
    output(["state": app.isTerminated ? "closed" : "requested", "name": app.localizedName ?? bundle])
} else if CommandLine.arguments.count == 1 {
    let frontPID = workspace.frontmostApplication?.processIdentifier
    let entries: [[String: Any]] = apps.sorted {
        ($0.localizedName ?? "").localizedStandardCompare($1.localizedName ?? "") == .orderedAscending
    }.map { app in
        var item: [String: Any] = ["pid": Int(app.processIdentifier), "bundle": app.bundleIdentifier!,
                                   "name": app.localizedName ?? app.bundleIdentifier!, "active": app.processIdentifier == frontPID]
        if let icon = app.icon {
            let image = NSImage(size: NSSize(width: 48, height: 48))
            image.lockFocus()
            icon.draw(in: NSRect(x: 0, y: 0, width: 48, height: 48))
            image.unlockFocus()
            if let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
               let png = bitmap.representation(using: .png, properties: [:]) {
                item["icon"] = png.base64EncodedString()
            }
        }
        return item
    }
    output(["apps": entries])
} else if CommandLine.arguments.count == 3, let pid = Int32(CommandLine.arguments[1]),
          let app = apps.first(where: { $0.processIdentifier == pid && $0.bundleIdentifier == CommandLine.arguments[2] }) {
    guard app.activate(options: []) else {
        output(["error": "Mac 未能切换到该应用"]); exit(1)
    }
    for _ in 0..<20 {
        if workspace.frontmostApplication?.processIdentifier == pid { output(["ok": true]); exit(0) }
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
    }
    output(["error": "应用未切换到前台，请检查 Mac 屏幕"]); exit(1)
} else {
    output(["error": "应用已退出或列表已过期，请刷新后重试"]); exit(1)
}
