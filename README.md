# Vibe Phone

**Coding Phone** · 用 iPhone 在局域网内远程控制 Mac 的小工具：**语音输入、触控板、快捷圆盘、应用切换**。Mac 端提供原生连接面板与扫码连接，iPhone 端是原生 SwiftUI App，另有基础网页遥控器备用。

> 作者：**Ailler** · 个人项目开源，未上架 App Store。欢迎 Issue / PR。

![使用演示](docs/demo.gif)

> 无声演示（约 18 秒）；也可下载 [MP4 版本](docs/demo.mp4)。

<p align="center">
  <img src="docs/screenshots/mac-panel.png" width="330" alt="Mac 端连接面板">
  &nbsp;&nbsp;
  <img src="docs/screenshots/ios-main.png" width="230" alt="iPhone 端主界面">
</p>
<p align="center"><sub>左：Mac 端原生连接面板　右：iPhone 端主界面（已连接）</sub></p>

## 功能特性

**iPhone 端（iOS 16+，SwiftUI）**

- **语音输入**：按住圆盘说话，识别文字后发送到 Mac 当前输入框；可自动输入或手动确认，上滑可仅保留文字不发送
- **快捷圆盘**：回车、搜索（Spotlight `⌘Space`）、Tab、撤销（`⌘Z`）、逐字退格等
- **触控板**：滑动移动 Mac 指针、轻点单击、左右键、按住拖动；带沙点纹理、虚拟指针与光影反馈
- **滚动控制**：语音与触控板模式常驻竖向滚动条，可发送滚轮事件
- **应用切换**：列出 Mac 运行中的应用与图标，点击切换；“退出当前”向 Mac 前台应用发送正常退出请求（不强制关闭，Finder / 终端受保护）
- **连接设置**：填写地址与连接码，或**扫描 Mac 面板二维码**自动填入并测试连接；可在 Mac 面板自定义连接码
- 深色界面、触觉反馈；设置保存在本机

**Mac 端（macOS 13+，原生 SwiftUI + Python 服务）**

- **原生连接面板**：“Vibe 服务.app”启动后显示运行状态、连接码（可隐藏 / 复制 / 自定义）、局域网地址（多网卡标“推荐”）、二维码、辅助功能授权状态；关闭窗口后服务继续后台运行
- **本地 HTTP 服务**：监听 `0.0.0.0:8765`，`X-Vibe-Token` 鉴权；连接码首次随机生成并持久化，可随时修改立即生效
- **控制能力**：文本粘贴、按键 / 快捷键、滚动、鼠标移动 / 点击 / 拖动、应用列表 / 切换 / 正常退出
- **备用网页遥控器**：`http://<Mac-IP>:8765/`，以及仅本机可访问的连接信息页 `http://127.0.0.1:8765/connect`
- **组网可用**：手机与 Mac 同一 Wi-Fi 即可；使用节点小宝 / Tailscale / ZeroTier 等组网时，填写 Mac 的虚拟 IP 也能连接

## 系统要求

| 端 | 要求 |
| --- | --- |
| Mac 服务 | macOS 13+；Python 3；Xcode Command Line Tools（`swiftc` 用于编译应用列表 helper，缺失时部分功能不可用）；需授予辅助功能权限 |
| iPhone App | iOS 16+；Xcode 15+ 与 Apple ID 签名（未上架 App Store）；首次需允许麦克风、语音识别、相机、本地网络 |

## 快速开始

### 1. 启动 Mac 端

**方式 A：下载安装包（推荐）**

1. 在 GitHub Releases 下载 `VibeMacService.dmg`，打开后把「Vibe 服务.app」拖进「应用程序」。
2. 首次打开若提示无法验证开发者（未公证）：在「应用程序」里右键 → 打开。
3. 启动后弹出原生连接面板，显示服务地址、连接码和二维码。
4. 点面板上的「去授权」，在「系统设置 → 隐私与安全性 → 辅助功能」中勾选「Vibe 服务」（授权后约 2 秒自动变绿）。

**方式 B：从源码运行**

```bash
python3 server.py        # 或双击「启动.command」以终端方式运行
```

终端会打印局域网地址与连接码；也可在浏览器访问 `http://127.0.0.1:8765/connect` 查看同一份连接信息。
两种方式不要同时运行（都会占用 8765 端口）。

### 2. 安装 iPhone 端

项目没有可直接安装的 ipa（iOS App 必须用开发者账号签名），需要用 Xcode 自己编译到手机：

```bash
cd ios
cp Config/Local.xcconfig.example Config/Local.xcconfig
# 编辑 Config/Local.xcconfig，填入自己的 DEVELOPMENT_TEAM 与 PRODUCT_BUNDLE_IDENTIFIER
open VibePhone.xcodeproj
```

在 Xcode 中选择自己的 iPhone 点 Run。首次安装需在 iPhone「设置 → 通用 → VPN 与设备管理」信任开发者证书（iOS 16+ 需开启开发者模式）。

### 3. 连接

1. 让 iPhone 与 Mac 处于同一局域网（或同一虚拟组网，如节点小宝）。
2. 打开 iPhone App 的**设置**，在「连接 Mac」中填写面板显示的地址（如 `http://192.168.3.39:8765`）与连接码。
3. 或直接点 **「扫码填入地址和连接码」**，扫描 Mac 面板上的二维码，自动填入并测试连接。
4. 状态胶囊变为绿色「已连接」即可回到主界面使用。

> 走节点小宝等组网连接时，地址填 Mac 的组网虚拟 IP（例如 `http://100.66.66.66:8765`），不是手机自己的虚拟 IP。

## 使用说明

- **语音输入**：按住圆盘说话，松开后识别；默认需点输入框右下角 ↑ 发送到 Mac，可在设置中开启“识别完成后自动输入 Mac”。发送文字通过 Mac 剪贴板粘贴，会替换原剪贴板内容。
- **触控板**：在触控板区域滑动移动指针，轻点等于单击；按住左键或右键并在触控板上滑动可拖动，松开结束。指针位置以 Mac 屏幕为准，App 不传输画面。
- **快捷圆盘**：回车、搜索（Spotlight `⌘Space`）、Tab、撤销、删除作用于 Mac 当前前台应用，先在 Mac 上点中目标输入框。
- **应用列表**：点击应用图标切换前台应用；「退出当前」需在手机上确认，若前后台应用变化会取消，避免误退。
- **滚动条**：控制区右侧竖向滚动条在语音与触控板模式均可用，可在设置中隐藏。
- **修改连接码**：Mac 面板连接码右侧铅笔图标，支持 6–32 位字母、数字、`-`、`_`，保存后立即生效；修改后手机端需同步更新连接码（二维码也会同步更新）。
- **安全提醒**：连接为未加密 HTTP（`http://`），仅限可信局域网或自己的组网内使用；不要在公共 Wi-Fi 或输入密码时使用，也不要将 8765 端口映射到公网。用完可点面板「退出服务」或 `⌘Q`。

## 项目结构

```
.
├── server.py              # Mac 端 HTTP 服务（/api/action）
├── VibePanel.swift        # Mac 原生连接面板（AppKit + SwiftUI）
├── connect.html           # 仅本机可访问的连接信息页
├── index.html             # 备用网页遥控器
├── MacApps.swift          # 应用列表 / 切换 / 正常退出 helper
├── QR.swift               # 二维码生成 helper（系统 Core Image）
├── 启动.command            # 终端方式启动脚本
├── mac/
│   └── Info.plist         # Mac App 配置模板
├── mac-icon/
│   ├── make-icon.swift    # 由 iOS 图标生成 macOS 规范图标
│   ├── AppIcon-1024.png
│   └── AppIcon.icns
├── ios/
│   ├── VibePhone.xcodeproj
│   ├── Config/
│   │   ├── Local.xcconfig.example  # 签名配置模板
│   │   └── Local.xcconfig          # 本地真实配置（已 gitignore）
│   └── VibePhone/
│       ├── ContentView.swift       # 主界面、圆盘、触控板、设置页
│       ├── QRScanner.swift         # 相机扫码
│       ├── VoiceInput.swift        # 语音识别
│       ├── Info.plist
│       └── Assets.xcassets/
├── scripts/
│   └── build-mac-app.sh   # 一键构建 Mac App 与 DMG
└── docs/
    └── screenshots/
```

## 打包与分发

### 打包 Mac 端

```bash
./scripts/build-mac-app.sh
# 指定签名证书（对外分发建议 Developer ID + 公证）：
SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" ./scripts/build-mac-app.sh
```

脚本会：编译 `VibePanel.swift` 为可执行文件 → 预编译 `MacApps.swift` / `QR.swift` helper → 组装 `Vibe 服务.app`（含 `mac/Info.plist`、图标与资源）→ 签名 → 输出根目录 `VibeMacService.dmg` 并校验。

手动步骤等价于：

```bash
xcrun swiftc -O -swift-version 5 -parse-as-library VibePanel.swift -o VibeService
xcrun swiftc -O MacApps.swift -o vibe-mac-apps
xcrun swiftc -O QR.swift -o vibe-qr
# 按 scripts/build-mac-app.sh 中的目录结构放入 Vibe 服务.app/Contents/
codesign --force --deep --sign - "Vibe 服务.app"
hdiutil create -volname "Vibe 服务" -srcfolder .build/dmg -ov -format UDZO VibeMacService.dmg
```

图标可重新生成：`xcrun swiftc -O mac-icon/make-icon.swift -o /tmp/make-icon && /tmp/make-icon ios/VibePhone/Assets.xcassets/AppIcon.appiconset/AppIcon.png /tmp/icon-1024.png`，再缩放成 `.iconset` 并用 `iconutil -c icns` 打包（仓库已带生成好的 `mac-icon/AppIcon.icns`）。

**分发注意**

- 不设置 `SIGN_IDENTITY` 时是 ad-hoc 签名：别人下载后首次需右键「打开」才能运行，且可能被 Gatekeeper 提示；对外正式分发建议用 Developer ID 签名并 `notarytool` 公证。
- 对方 Mac 需要 Python 3 与 Xcode Command Line Tools；否则应用列表、退出当前、网页二维码等依赖 helper 的功能会不可用。

### 打包 iPhone 端

```bash
cd ios
cp Config/Local.xcconfig.example Config/Local.xcconfig   # 第一次使用
xcodebuild -project VibePhone.xcodeproj -scheme VibePhone \
  -configuration Debug -destination 'generic/platform=iOS' \
  -derivedDataPath build build
# 安装到连接的设备：
xcrun devicectl device install app --device <UDID> build/Build/Products/Debug-iphoneos/VibePhone.app
```

也可以用 Xcode 打开工程直接 Run，或 Archive 后通过 TestFlight / Ad Hoc 分发。

**能否把已安装的 App 或 ipa 直接发给别人用？**

- **Mac 端 DMG：可以**分享，但对方需要右键打开（未公证）、装 Xcode CLT / Python 3，并手动授权辅助功能。放到 GitHub Releases 最方便。
- **iPhone 端：不可以**。iOS 应用签名绑定开发者账号与设备，你本机签好的 `VibePhone.app` / ipa 别人装不了；对方需要用自己的 Apple ID 按上面步骤自己编译，或者你通过付费的 TestFlight / App Store 分发。

## 安全与已知限制

- 通信为**未加密 HTTP**，连接码可控制这台 Mac 的输入、鼠标与应用退出，仅限可信网络；请勿将端口暴露到公网。
- 没有屏幕直播，鼠标位置和操作结果需要在 Mac 屏幕上确认。
- 按键作用于 Mac 当前前台应用；部分应用不响应模拟按键或需要额外权限。
- Mac 锁屏时无法操作；输入文字依赖剪贴板。
- 预览功能每 2.5 秒读取前台应用与可读取的文本控件，需要辅助功能与自动化权限，不支持的控件显示“无法读取”。
- 应用列表与退出当前依赖 `swiftc` 编译 helper，首次使用会有 1–2 秒编译；更新源码后建议重启服务。
- 仅提供 iPhone（iOS）客户端与 macOS 服务端，不含 Windows / Android 支持。
- 应用未采集或上传数据；语音识别由系统语音框架处理。

## 常见问题

- **连不上**：确认手机与 Mac 同一 Wi-Fi / 组网；在 Mac 面板确认地址；确认 macOS 防火墙放行 Python / Vibe 服务；检查连接码是否与面板一致。
- **发送按键无效**：到「系统设置 → 隐私与安全性 → 辅助功能」勾选「Vibe 服务」（或启动它的终端），面板状态变绿后重试。
- **提示 ATS / 无法建立安全连接**：使用新版 iPhone App（Info.plist 已允许 HTTP）。
- **退出当前没反应**：目标应用可能弹出保存确认；确认后前台应用变化会取消退出（防误退）。
- **改完连接码手机失效**：在手机设置里更新为新连接码，或重新扫 Mac 面板二维码。

## License

[MIT](LICENSE) © Ailler
