import AppKit
import Carbon
import AVFoundation
import UniformTypeIdentifiers

enum CastKind: String, CaseIterable {
    case pattern, image, video, sbs, head3d, game, depth, screen, text, color

    var title: String {
        switch self {
        case .pattern: return L10n.s("测试图")
        case .image: return L10n.s("图片")
        case .video: return L10n.s("视频")
        case .sbs: return L10n.s("3D（左右）")
        case .head3d: return L10n.s("头动 3D")
        case .game: return L10n.s("游戏视角")
        case .depth: return L10n.s("2D→3D 实时")
        case .screen: return L10n.s("屏幕 3D 实时")
        case .text: return L10n.s("文字")
        case .color: return L10n.s("纯色")
        }
    }
}

final class CastWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var controlWindow: NSWindow!
    private var screenPopup: NSPopUpButton!
    private var modePopup: NSPopUpButton!
    private var kindPopup: NSPopUpButton!
    private var fileRow: NSStackView!
    private var textRow: NSStackView!
    private var colorRow: NSStackView!
    private var fileButton: NSButton!
    private var fileLabel: NSTextField!
    private var textField: NSTextField!
    private var colorWell: NSColorWell!
    private var startButton: NSButton!
    private var stopButton: NSButton!
    private var deviceStatus: NSTextField!
    private var modeStatus: NSTextField!
    private var hintLabel: NSTextField!

    private var screens: [NSScreen] = []
    private var selectedFileURL: URL?
    private var castWindow: CastWindow?
    private var castScreenID: CGDirectDisplayID = 0
    private var castPlayer: AVQueuePlayer?
    private var castLooper: AVPlayerLooper?
    private var patternView: TestPatternView?
    private var escapeMonitor: Any?
    private var auto3DCheckbox: NSButton!
    private var didAuto3D = false
    private var forceAuto3D: Bool?
    private var headTracker: HeadTracker?
    private var headView: Head3DView?
    private var gameView: GameView?
    private var depthView: DepthSBSView?
    private var screenExitPanel: NSPanel?
    private var escapeHotKey: EventHotKeyRef?
    private var escapeHotKeyHandler: EventHandlerRef?
    private var didFullSBS = false
    private var userPickedScreen = false
    private var languagePopup: NSPopUpButton!

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()

        let arguments = CommandLine.arguments
        if arguments.contains("--list") {
            printScreenReport()
            exit(0)
        }
        if let index = arguments.firstIndex(of: "--cast") {
            runCLI(castIndex: index)
            return
        }

        buildControlWindow()
        refreshDisplays()
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationWillTerminate(_ notification: Notification) {
        stopCast()
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === controlWindow else { return }
        stopCast()
        NSApp.terminate(nil)
    }

    // MARK: - Menu

    private func buildMenu() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: L10n.s("关于 RokidCast"),
                        action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
                        keyEquivalent: "")
        appMenu.addItem(.separator())
        let stopItem = NSMenuItem(title: L10n.s("停止投屏"), action: #selector(stopCastAction), keyEquivalent: ".")
        stopItem.keyEquivalentModifierMask = [.command]
        stopItem.target = self
        appMenu.addItem(stopItem)
        appMenu.addItem(.separator())
        let resetItem = NSMenuItem(title: L10n.s("切回 2D"), action: #selector(reset2DAction), keyEquivalent: "0")
        resetItem.target = self
        appMenu.addItem(resetItem)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: L10n.s("退出 RokidCast"),
                        action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu

        NSApp.mainMenu = mainMenu
    }

    // MARK: - Control window

    private func buildControlWindow() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 460),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered, defer: false)
        window.title = L10n.s("RokidCast · 投到 Rokid Max")
        window.delegate = self
        window.isReleasedWhenClosed = false

        let title = textLabel("RokidCast", size: 24, weight: .bold)
        let subtitle = textLabel(L10n.s("把选定的内容全屏投到 Rokid Max 眼镜上"),
                                 size: 12, color: .secondaryLabelColor)

        deviceStatus = textLabel(L10n.s("正在检测…"), size: 12)
        deviceStatus.maximumNumberOfLines = 2
        deviceStatus.lineBreakMode = .byWordWrapping
        modeStatus = textLabel("", size: 11, color: .secondaryLabelColor)

        screenPopup = NSPopUpButton(frame: .zero, pullsDown: false)
        screenPopup.target = self
        screenPopup.action = #selector(screenSelectionChanged)
        screenPopup.widthAnchor.constraint(equalToConstant: 300).isActive = true

        let refreshButton = NSButton(title: L10n.s("刷新"), target: self, action: #selector(refreshDisplays))
        refreshButton.bezelStyle = .rounded

        modePopup = NSPopUpButton(frame: .zero, pullsDown: false)
        modePopup.widthAnchor.constraint(equalToConstant: 250).isActive = true

        let applyModeButton = NSButton(title: L10n.s("应用"), target: self, action: #selector(applyModeAction))
        applyModeButton.bezelStyle = .rounded

        kindPopup = NSPopUpButton(frame: .zero, pullsDown: false)
        for kind in CastKind.allCases { kindPopup.addItem(withTitle: kind.title) }
        kindPopup.target = self
        kindPopup.action = #selector(kindChanged)
        kindPopup.widthAnchor.constraint(equalToConstant: 200).isActive = true

        auto3DCheckbox = NSButton(checkboxWithTitle: L10n.s("自动切 3D（SBS）"), target: nil, action: nil)
        auto3DCheckbox.state = .on
        let reset2DButton = NSButton(title: L10n.s("切回 2D"), target: self, action: #selector(reset2DAction))
        reset2DButton.bezelStyle = .rounded

        fileButton = NSButton(title: L10n.s("选择图片…"), target: self, action: #selector(chooseFileAction))
        fileButton.bezelStyle = .rounded
        fileLabel = textLabel(L10n.s("未选择"), size: 12, color: .secondaryLabelColor)
        fileLabel.lineBreakMode = .byTruncatingMiddle
        fileLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        fileRow = makeRow([rowLabel(L10n.s("文件")), fileButton, fileLabel])

        textField = NSTextField()
        textField.placeholderString = L10n.s("输入要投屏的文字…")
        textField.font = .systemFont(ofSize: 13)
        textField.widthAnchor.constraint(equalToConstant: 420).isActive = true
        textRow = makeRow([rowLabel(L10n.s("文字")), textField])

        colorWell = NSColorWell()
        colorWell.color = .systemTeal
        colorWell.widthAnchor.constraint(equalToConstant: 44).isActive = true
        colorRow = makeRow([rowLabel(L10n.s("颜色")), colorWell,
                            textLabel(L10n.s("点击色块选择颜色"), size: 12, color: .secondaryLabelColor)])

        startButton = NSButton(title: L10n.s("开始投屏"), target: self, action: #selector(startCastAction))
        startButton.bezelStyle = .rounded
        startButton.bezelColor = .controlAccentColor
        startButton.widthAnchor.constraint(equalToConstant: 130).isActive = true
        stopButton = NSButton(title: L10n.s("停止"), target: self, action: #selector(stopCastAction))
        stopButton.bezelStyle = .rounded
        stopButton.widthAnchor.constraint(equalToConstant: 90).isActive = true
        stopButton.isEnabled = false

        hintLabel = textLabel(L10n.s("投屏时按 ESC 或 ⌘. 退出；控制面板会留在后台。"),
                              size: 11, color: .tertiaryLabelColor)
        hintLabel.maximumNumberOfLines = 2
        hintLabel.lineBreakMode = .byWordWrapping

        let header = NSStackView(views: [title, subtitle])
        header.orientation = .vertical
        header.alignment = .leading
        header.spacing = 2

        let statusStack = NSStackView(views: [deviceStatus, modeStatus])
        statusStack.orientation = .vertical
        statusStack.alignment = .leading
        statusStack.spacing = 2

        let languages: [AppLanguage] = [.system, .chinese, .english]
        languagePopup = NSPopUpButton(frame: .zero, pullsDown: false)
        for language in languages { languagePopup.addItem(withTitle: language.menuTitle) }
        languagePopup.selectItem(at: languages.firstIndex(of: AppLanguage.current) ?? 0)
        languagePopup.target = self
        languagePopup.action = #selector(languageChanged)
        languagePopup.widthAnchor.constraint(equalToConstant: 220).isActive = true
        let languageLabel = textLabel("Language", size: 11, color: .secondaryLabelColor)
        languageLabel.alignment = .right
        languageLabel.widthAnchor.constraint(equalToConstant: 52).isActive = true

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 9
        stack.translatesAutoresizingMaskIntoConstraints = false

        stack.addArrangedSubview(header)
        stack.setCustomSpacing(14, after: header)
        stack.addArrangedSubview(statusStack)
        stack.addArrangedSubview(separator())
        stack.addArrangedSubview(makeRow([languageLabel, languagePopup]))
        stack.addArrangedSubview(makeRow([rowLabel(L10n.s("显示器")), screenPopup, refreshButton]))
        stack.addArrangedSubview(makeRow([rowLabel(L10n.s("分辨率")), modePopup, applyModeButton]))
        stack.addArrangedSubview(separator())
        stack.addArrangedSubview(makeRow([rowLabel(L10n.s("内容")), kindPopup]))
        stack.addArrangedSubview(makeRow([rowLabel("3D"), auto3DCheckbox, reset2DButton]))
        stack.addArrangedSubview(fileRow)
        stack.addArrangedSubview(textRow)
        stack.addArrangedSubview(colorRow)
        stack.addArrangedSubview(separator())
        stack.addArrangedSubview(makeRow([startButton, stopButton]))
        stack.addArrangedSubview(hintLabel)

        kindChanged()

        let root = NSView()
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 18),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: root.bottomAnchor, constant: -16),
        ])

        window.contentView = root
        root.layoutSubtreeIfNeeded()
        let height = max(300, stack.frame.height + 34)
        window.setContentSize(NSSize(width: 560, height: height))
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        controlWindow = window
    }

    private func textLabel(_ string: String, size: CGFloat = 13,
                           weight: NSFont.Weight = .regular,
                           color: NSColor = .labelColor) -> NSTextField {
        let label = NSTextField(labelWithString: string)
        label.font = .systemFont(ofSize: size, weight: weight)
        label.textColor = color
        label.lineBreakMode = .byTruncatingTail
        return label
    }

    private func rowLabel(_ string: String) -> NSTextField {
        let label = textLabel(string, size: 12, color: .secondaryLabelColor)
        label.alignment = .right
        label.widthAnchor.constraint(equalToConstant: 72).isActive = true
        return label
    }

    private func makeRow(_ views: [NSView]) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 8
        stack.widthAnchor.constraint(equalToConstant: 520).isActive = true
        return stack
    }

    private func separator() -> NSBox {
        let box = NSBox()
        box.boxType = .separator
        box.widthAnchor.constraint(equalToConstant: 520).isActive = true
        return box
    }

    // MARK: - Display state

    @objc private func refreshDisplays() {
        screens = NSScreen.screens
        let previous = selectedScreen().map(DisplaySupport.id(of:))
        screenPopup.removeAllItems()

        for screen in screens {
            let mode = DisplaySupport.currentMode(of: screen)
            let suffix = mode.map { " · \($0.width)×\($0.height)" } ?? ""
            screenPopup.addItem(withTitle: "\(screen.localizedName)\(suffix)")
        }

        var index = screens.firstIndex(where: DisplaySupport.isRokid) ?? 0
        if userPickedScreen,
           let previous,
           let match = screens.firstIndex(where: { DisplaySupport.id(of: $0) == previous }) {
            index = match
        }
        if !screens.isEmpty {
            screenPopup.selectItem(at: index)
        }
        refreshModes()
        updateStatus()
    }

    @objc private func screenSelectionChanged() {
        userPickedScreen = true
        refreshModes()
        updateStatus()
    }

    private func refreshModes() {
        modePopup.removeAllItems()
        guard let screen = selectedScreen() else { return }
        let modes = DisplaySupport.modes(of: screen)
        for mode in modes { modePopup.addItem(withTitle: mode.label) }
        if let current = DisplaySupport.currentMode(of: screen),
           let index = modes.firstIndex(of: current) {
            modePopup.selectItem(at: index)
        } else if !modes.isEmpty {
            modePopup.selectItem(at: 0)
        }
    }

    private func updateStatus() {
        guard let screen = selectedScreen() else {
            deviceStatus.stringValue = L10n.s("未找到可用显示器")
            modeStatus.stringValue = ""
            return
        }
        let isRokid = DisplaySupport.isRokid(screen)
        deviceStatus.stringValue = isRokid
            ? L10n.f("已连接：%@", screen.localizedName)
            : L10n.f("当前屏幕：%@（未检测到 Rokid）", screen.localizedName)
        deviceStatus.textColor = isRokid ? .labelColor : .systemOrange

        let current = DisplaySupport.currentMode(of: screen)
        let top = DisplaySupport.modes(of: screen).first
        modeStatus.stringValue = L10n.f("当前 %@ · 可用上限 %@", current?.label ?? "?", top?.label ?? "?")
    }

    @objc private func languageChanged() {
        let languages: [AppLanguage] = [.system, .chinese, .english]
        let index = languagePopup.indexOfSelectedItem
        guard index >= 0, index < languages.count else { return }
        AppLanguage.current = languages[index]
        rebuildControlWindow()
    }

    private func rebuildControlWindow() {
        let old = controlWindow
        controlWindow = nil
        buildMenu()
        buildControlWindow()
        refreshDisplays()
        old?.orderOut(nil)
        old?.close()
    }

    @objc private func applyModeAction() {
        guard let screen = selectedScreen() else { return }
        let modes = DisplaySupport.modes(of: screen)
        let index = modePopup.indexOfSelectedItem
        guard index >= 0, index < modes.count else { return }
        let target = modes[index]
        if DisplaySupport.apply(target, to: screen) {
            refreshDisplays()
            hintLabel.stringValue = L10n.f("已切换到 %@。", target.label)
        } else {
            showAlert(L10n.s("切换失败"), L10n.f("无法把显示器切到 %@。", target.label))
        }
    }

    @objc private func screensChanged() {
        refreshDisplays()
        guard let window = castWindow else { return }
        if let screen = NSScreen.screens.first(where: { DisplaySupport.id(of: $0) == castScreenID }) {
            window.setFrame(screen.frame, display: true)
        } else {
            stopCast()
        }
    }

    private func selectedScreen() -> NSScreen? {
        guard let popup = screenPopup, !screens.isEmpty else {
            return DisplaySupport.glasses
        }
        let index = popup.indexOfSelectedItem
        guard index >= 0, index < screens.count else {
            return DisplaySupport.glasses ?? screens.first
        }
        return screens[index]
    }

    private func selectedKind() -> CastKind {
        let index = kindPopup.indexOfSelectedItem
        guard index >= 0, index < CastKind.allCases.count else { return .pattern }
        return CastKind.allCases[index]
    }

    // MARK: - Content controls

    @objc private func kindChanged() {
        let kind = selectedKind()
        let needsFile = kind == .image || kind == .video || kind == .sbs || kind == .depth
        fileRow.isHidden = !needsFile
        textRow.isHidden = kind != .text
        colorRow.isHidden = kind != .color
        switch kind {
        case .image: fileButton.title = L10n.s("选择图片…")
        case .sbs: fileButton.title = L10n.s("选择 3D 视频…")
        case .depth: fileButton.title = L10n.s("选择 2D 视频…")
        default: fileButton.title = L10n.s("选择视频…")
        }
        if !needsFile {
            selectedFileURL = nil
            fileLabel.stringValue = L10n.s("未选择")
        }
        switch kind {
        case .sbs:
            hintLabel.stringValue = L10n.s("SBS：开始投屏后自动切 3D，停止自动回 2D；失败时长按亮度键约 2 秒。")
        case .head3d:
            hintLabel.stringValue = L10n.s("头动 3D：戴上后左右转头换视角；R 重置，ESC 退出。")
        case .game:
            hintLabel.stringValue = L10n.s("游戏视角：第一人称无限隧道，头动看四周；R 重置，ESC 退出。")
        case .depth:
            hintLabel.stringValue = L10n.s("2D→3D 实时：普通视频实时深度转 SBS；[ ] 调强度，ESC 退出。")
        case .screen:
            hintLabel.stringValue = L10n.s("屏幕 3D：实时抓屏转 3D；首次需屏幕录制权限，[ ] 调强度。")
        default:
            hintLabel.stringValue = L10n.s("投屏时按 ESC 或 ⌘. 退出；控制面板会留在后台。")
        }
        if kind == .sbs {
            fileLabel.stringValue = selectedFileURL?.lastPathComponent ?? L10n.s("未选择")
        }
    }

    @objc private func chooseFileAction() {
        let kind = selectedKind()
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = (kind == .video || kind == .sbs || kind == .depth) ? [.movie] : [.image]
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        selectedFileURL = url
        fileLabel.stringValue = url.lastPathComponent
    }

    @objc private func startCastAction() {
        guard let screen = selectedScreen() else {
            showAlert(L10n.s("没有可用的显示器"), L10n.s("请先连接 Rokid Max。"))
            return
        }
        let kind = selectedKind()
        var image: NSImage?
        var videoURL: URL?
        var text = ""
        let color = colorWell.color

        switch kind {
        case .image:
            guard let url = selectedFileURL, let loaded = NSImage(contentsOf: url) else {
                showAlert(L10n.s("请选择图片"), L10n.s("先点击“选择图片…”再开始投屏。"))
                return
            }
            image = loaded
        case .video, .sbs, .depth:
            guard let url = selectedFileURL, FileManager.default.fileExists(atPath: url.path) else {
                showAlert(L10n.s("请选择视频"), L10n.s("先选择要播放的视频文件。"))
                return
            }
            videoURL = url
        case .text:
            text = textField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else {
                showAlert(L10n.s("请输入文字"), L10n.s("文字内容不能为空。"))
                return
            }
        case .color, .pattern, .head3d, .game, .screen:
            break
        }

        let targetScreen = screen
        if cast(kind: kind, screen: targetScreen, image: image,
                videoURL: videoURL, text: text, color: color) {
            updateCastState(true)
        } else if kind == .head3d {
            showAlert(L10n.s("无法读取 IMU"), L10n.s("请确认 Rokid Max 已连接，且没有其他程序独占 HID。"))
        }
    }

    // MARK: - Casting

    @discardableResult
    private func cast(kind: CastKind, screen: NSScreen, image: NSImage?,
                      videoURL: URL?, text: String, color: NSColor) -> Bool {
        stopCast()
        let frame = screen.frame
        let content: NSView

        switch kind {
        case .pattern:
            let mode = DisplaySupport.currentMode(of: screen)
            let view = TestPatternView(
                device: "\(screen.localizedName) \(Int(frame.width))×\(Int(frame.height))",
                mode: "mode \(mode?.width ?? 0)×\(mode?.height ?? 0) @ \(mode?.refresh ?? 0) Hz · grid \(frame.width >= 1600 ? 160 : 120) · \(L10n.s("ESC 退出"))")
            patternView = view
            content = view
        case .image:
            guard let image else { return false }
            content = ImageCastView(image: image)
        case .video, .sbs:
            guard let videoURL else { return false }
            let player = AVQueuePlayer()
            let looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: videoURL))
            player.play()
            castPlayer = player
            castLooper = looper

            let videoView = VideoCastView(player: player, fill: kind == .sbs)
            if kind == .sbs {
                let container = NSView()
                videoView.translatesAutoresizingMaskIntoConstraints = false
                container.addSubview(videoView)
                NSLayoutConstraint.activate([
                    videoView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                    videoView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                    videoView.topAnchor.constraint(equalTo: container.topAnchor),
                    videoView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
                ])

                let banner = BannerView(text: L10n.s("SBS 3D · 自动切换中；若未生效请长按亮度键 2 秒"))
                banner.translatesAutoresizingMaskIntoConstraints = false
                container.addSubview(banner)
                NSLayoutConstraint.activate([
                    banner.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                    banner.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                    banner.topAnchor.constraint(equalTo: container.topAnchor),
                    banner.bottomAnchor.constraint(equalTo: container.bottomAnchor),
                ])
                DispatchQueue.main.asyncAfter(deadline: .now() + 9) {
                    NSAnimationContext.runAnimationGroup { context in
                        context.duration = 0.8
                        banner.animator().alphaValue = 0
                    }
                }
                content = container
            } else {
                content = videoView
            }
        case .text:
            content = TextCastView(text: text)
        case .color:
            content = ColorCastView(color: color)
        case .screen:
            if !CGPreflightScreenCaptureAccess() {
                CGRequestScreenCaptureAccess()
                showScreenPermissionAlert()
                return false
            }
            let castID = DisplaySupport.id(of: screen)
            let multiDisplay = NSScreen.screens.count > 1
            let screenView = DepthSBSView(videoURL: nil, screen: true, castDisplayID: castID)
            screenView.adjustStrength(-0.01)
            depthView = screenView

            let container = NSView()
            screenView.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(screenView)
            NSLayoutConstraint.activate([
                screenView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                screenView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                screenView.topAnchor.constraint(equalTo: container.topAnchor),
                screenView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            ])
            let banner = BannerView(text: multiDisplay
                ? L10n.s("屏幕 3D · 抓 Mac 屏投到眼镜 · 在 Mac 屏上正常操作 · \(L10n.s("ESC 退出"))")
                : L10n.s("单屏：仅观看，无法准确点击 · 开盖/接副屏后可边操作边看 · \(L10n.s("ESC 退出"))"))
            banner.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(banner)
            NSLayoutConstraint.activate([
                banner.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                banner.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                banner.topAnchor.constraint(equalTo: container.topAnchor),
                banner.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            ])
            DispatchQueue.main.asyncAfter(deadline: .now() + 12) {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.8
                    banner.animator().alphaValue = 0
                }
            }
            content = container
        case .depth:
            guard let videoURL else { return false }
            let depthView = DepthSBSView(videoURL: videoURL)
            self.depthView = depthView

            let container = NSView()
            depthView.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(depthView)
            NSLayoutConstraint.activate([
                depthView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                depthView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                depthView.topAnchor.constraint(equalTo: container.topAnchor),
                depthView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            ])
            let banner = BannerView(text: L10n.s("2D→3D 实时 · 模型预热约 7 秒 · [ ] 调立体强度 · \(L10n.s("ESC 退出"))"))
            banner.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(banner)
            NSLayoutConstraint.activate([
                banner.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                banner.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                banner.topAnchor.constraint(equalTo: container.topAnchor),
                banner.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            ])
            DispatchQueue.main.asyncAfter(deadline: .now() + 12) {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.8
                    banner.animator().alphaValue = 0
                }
            }
            content = container
        case .game:
            let tracker = HeadTracker()
            guard tracker.start() else { return false }
            headTracker = tracker
            let gameView = GameView(tracker: tracker)
            self.gameView = gameView

            let container = NSView()
            gameView.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(gameView)
            NSLayoutConstraint.activate([
                gameView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                gameView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                gameView.topAnchor.constraint(equalTo: container.topAnchor),
                gameView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            ])
            let banner = BannerView(text: L10n.s("头动看四周 · R 重置 · \(L10n.s("ESC 退出"))"))
            banner.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(banner)
            NSLayoutConstraint.activate([
                banner.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                banner.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                banner.topAnchor.constraint(equalTo: container.topAnchor),
                banner.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            ])
            DispatchQueue.main.asyncAfter(deadline: .now() + 9) {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.8
                    banner.animator().alphaValue = 0
                }
            }
            content = container
        case .head3d:
            let tracker = HeadTracker()
            guard tracker.start() else { return false }
            headTracker = tracker
            let headView = Head3DView(tracker: tracker)
            self.headView = headView

            let container = NSView()
            headView.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(headView)
            NSLayoutConstraint.activate([
                headView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                headView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                headView.topAnchor.constraint(equalTo: container.topAnchor),
                headView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            ])
            let banner = BannerView(text: L10n.s("转头约 180° 看背面 · R 重置 · \(L10n.s("ESC 退出"))"))
            banner.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(banner)
            NSLayoutConstraint.activate([
                banner.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                banner.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                banner.topAnchor.constraint(equalTo: container.topAnchor),
                banner.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            ])
            DispatchQueue.main.asyncAfter(deadline: .now() + 9) {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.8
                    banner.animator().alphaValue = 0
                }
            }
            content = container
        }

        let window = CastWindow(contentRect: frame, styleMask: [.borderless],
                                backing: .buffered, defer: false, screen: screen)
        window.setFrame(frame, display: true)
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.isOpaque = true
        window.backgroundColor = .black
        window.hasShadow = false
        window.isMovable = false
        window.isReleasedWhenClosed = false
        window.contentView = content
        if kind == .screen {
            window.ignoresMouseEvents = true
            window.orderFrontRegardless()
            if #available(macOS 14.0, *) { NSApp.deactivate() }
            let panelScreen = NSScreen.screens.count > 1
                ? (NSScreen.screens.first(where: { !DisplaySupport.isRokid($0) }) ?? screen)
                : screen
            showScreenControls(on: panelScreen)
        } else {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            window.makeFirstResponder(content)
        }

        castWindow = window
        castScreenID = DisplaySupport.id(of: screen)
        installEscapeMonitor()

        if !didFullSBS,
           (kind == .sbs || kind == .head3d || kind == .game || kind == .depth || kind == .screen),
           forceAuto3D ?? (auto3DCheckbox?.state == .on) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                guard let self, self.castWindow != nil else { return }
                if RokidControl.setDisplayMode(RokidControl.modeHalfSBS) {
                    self.didAuto3D = true
                    self.hintLabel?.stringValue = L10n.s("已自动切到 SBS 3D；停止投屏会自动回 2D。")
                } else {
                    self.hintLabel?.stringValue = L10n.s("自动切 3D 失败，请长按亮度键约 2 秒。")
                }
            }
        }
        return true
    }

    private func installEscapeMonitor() {
        guard escapeMonitor == nil else { return }
        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 {
                self?.stopCast()
                return nil
            }
            if event.keyCode == 33 {
                if let depth = self?.depthView { depth.adjustStrength(-0.005); return nil }
                if let game = self?.gameView { game.adjustEyeSeparation(-0.005); return nil }
            }
            if event.keyCode == 30 {
                if let depth = self?.depthView { depth.adjustStrength(0.005); return nil }
                if let game = self?.gameView { game.adjustEyeSeparation(0.005); return nil }
            }
            if event.keyCode == 15, let tracker = self?.headTracker {
                tracker.recenter()
                self?.hintLabel?.stringValue = L10n.s("视角已重置。")
                return nil
            }
            return event
        }
    }

    @objc private func stopCastAction() {
        stopCast()
    }

    @discardableResult
    private func enableFullSBS() -> Bool {
        guard RokidControl.setDisplayMode(1) else { return false }
        var target: NSScreen?
        for _ in 0..<30 {
            Thread.sleep(forTimeInterval: 0.1)
            if let glasses = DisplaySupport.glasses,
               DisplaySupport.modes(of: glasses).contains(where: { $0.width == 3840 && $0.height == 1080 }) {
                target = glasses
                break
            }
        }
        guard let target,
              let mode = DisplaySupport.modes(of: target).first(where: { $0.width == 3840 && $0.height == 1080 }),
              DisplaySupport.apply(mode, to: target) else {
            return false
        }
        Thread.sleep(forTimeInterval: 0.4)
        didFullSBS = true
        return true
    }

    private func restoreHalfSBS() {
        guard didFullSBS else { return }
        didFullSBS = false
        _ = RokidControl.setDisplayMode(0)
        Thread.sleep(forTimeInterval: 0.7)
        if let glasses = DisplaySupport.glasses,
           let mode = DisplaySupport.modes(of: glasses).first(where: { $0.width == 1920 && $0.height == 1080 }) {
            _ = DisplaySupport.apply(mode, to: glasses)
        }
    }

    private func showScreenControls(on screen: NSScreen) {
        registerEscapeHotKey()
        let panel = NSPanel(
            contentRect: NSRect(x: screen.frame.maxX - 250, y: screen.frame.maxY - 64,
                                width: 234, height: 36),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary]
        let minus = NSButton(title: "−", target: self, action: #selector(decreaseStrengthAction))
        minus.bezelStyle = .rounded
        minus.frame = NSRect(x: 0, y: 3, width: 30, height: 30)
        let plus = NSButton(title: "+", target: self, action: #selector(increaseStrengthAction))
        plus.bezelStyle = .rounded
        plus.frame = NSRect(x: 36, y: 3, width: 30, height: 30)
        let exit = NSButton(title: L10n.s("退出 3D (ESC)"), target: self, action: #selector(stopCastAction))
        exit.bezelStyle = .rounded
        exit.frame = NSRect(x: 72, y: 3, width: 158, height: 30)
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 234, height: 36))
        container.addSubview(minus)
        container.addSubview(plus)
        container.addSubview(exit)
        panel.contentView = container
        panel.orderFrontRegardless()
        screenExitPanel = panel
    }

    private func registerEscapeHotKey() {
        guard escapeHotKey == nil else { return }
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                      eventKind: UInt32(kEventHotKeyPressed))
        let handler: EventHandlerUPP = { _, _, userData in
            guard let userData else { return noErr }
            let delegate = Unmanaged<AppDelegate>.fromOpaque(userData).takeUnretainedValue()
            DispatchQueue.main.async { delegate.stopCast() }
            return noErr
        }
        InstallEventHandler(GetApplicationEventTarget(), handler, 1, &eventType,
                            Unmanaged.passUnretained(self).toOpaque(), &escapeHotKeyHandler)
        let hotKeyID = EventHotKeyID(signature: OSType(0x524B4453), id: 1)
        let status = RegisterEventHotKey(UInt32(kVK_Escape), 0, hotKeyID,
                                         GetApplicationEventTarget(), 0, &escapeHotKey)
        FileHandle.standardError.write("escape hotkey status: \(status)\n".data(using: .utf8)!)
    }

    @objc private func decreaseStrengthAction() {
        depthView?.adjustStrength(-0.005)
    }

    @objc private func increaseStrengthAction() {
        depthView?.adjustStrength(0.005)
    }

    @objc private func reset2DAction() {
        if RokidControl.setDisplayMode(RokidControl.mode2D) {
            didAuto3D = false
            hintLabel?.stringValue = L10n.s("已切回 2D。")
        } else {
            hintLabel?.stringValue = L10n.s("切回 2D 失败，请长按亮度键。")
        }
    }

    private func stopCast() {
        restoreHalfSBS()
        if let panel = screenExitPanel {
            panel.orderOut(nil)
            panel.close()
            screenExitPanel = nil
        }
        if let hotKey = escapeHotKey {
            UnregisterEventHotKey(hotKey)
            escapeHotKey = nil
        }
        if let handler = escapeHotKeyHandler {
            RemoveEventHandler(handler)
            escapeHotKeyHandler = nil
        }
        if didAuto3D {
            RokidControl.setDisplayMode(RokidControl.mode2D)
            didAuto3D = false
        }
        if let monitor = escapeMonitor {
            NSEvent.removeMonitor(monitor)
            escapeMonitor = nil
        }
        patternView?.stop()
        patternView = nil
        headView?.stop()
        headView = nil
        gameView?.stop()
        gameView = nil
        depthView?.stop()
        depthView = nil
        headTracker?.stop()
        headTracker = nil
        castPlayer?.pause()
        castPlayer = nil
        castLooper = nil
        if let window = castWindow {
            window.orderOut(nil)
            window.contentView = nil
            window.close()
        }
        castWindow = nil
        castScreenID = 0
        updateCastState(false)
    }

    private func updateCastState(_ casting: Bool) {
        guard startButton != nil else { return }
        startButton.title = casting ? L10n.s("重新投屏") : L10n.s("开始投屏")
        stopButton.isEnabled = casting
    }

    // MARK: - CLI

    private func runCLI(castIndex: Int) {
        let arguments = CommandLine.arguments
        func value(_ flag: String) -> String? {
            guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else {
                return nil
            }
            return arguments[index + 1]
        }

        forceAuto3D = !arguments.contains("--no-auto-3d")

        guard castIndex + 1 < arguments.count, let kind = CastKind(rawValue: arguments[castIndex + 1]) else {
            print("usage: RokidCast --cast pattern|image|video|sbs|head3d|game|depth|screen|text|color [--file path] [--text s] [--color #RRGGBB] [--duration sec] [--mode 1920x1080@60] [--no-auto-3d]")
            exit(2)
        }

        var screen: NSScreen?
        if let selector = value("--screen") {
            if let index = Int(selector), index >= 0, index < NSScreen.screens.count {
                screen = NSScreen.screens[index]
            } else {
                screen = NSScreen.screens.first {
                    $0.localizedName.localizedCaseInsensitiveContains(selector)
                }
            }
        }
        guard let target = screen ?? DisplaySupport.glasses else {
            print("no display found")
            exit(1)
        }

        if let modeText = value("--mode"), let mode = parseMode(modeText, on: target) {
            _ = DisplaySupport.apply(mode, to: target)
        }

        var image: NSImage?
        var videoURL: URL?
        if let path = value("--file") {
            image = NSImage(contentsOfFile: path)
            if kind == .video || kind == .sbs || kind == .depth { videoURL = URL(fileURLWithPath: path) }
        }
        let text = value("--text") ?? ""
        let color = value("--color").flatMap { NSColor(hex: $0) } ?? .black

        guard cast(kind: kind, screen: target, image: image,
                   videoURL: videoURL, text: text, color: color) else {
            print("cast failed")
            exit(1)
        }
        let mode = DisplaySupport.currentMode(of: target)?.label ?? "?"
        print("casting \(kind.rawValue) on \(target.localizedName) (\(mode))")

        if let durationText = value("--duration"), let duration = Double(durationText) {
            DispatchQueue.main.asyncAfter(deadline: .now() + duration) {
                self.stopCast()
                exit(0)
            }
        }
    }

    private func parseMode(_ text: String, on screen: NSScreen) -> DisplayModeInfo? {
        let normalized = text.lowercased().replacingOccurrences(of: "×", with: "x")
        let parts = normalized.split(separator: "@")
        let dimensions = parts[0].split(separator: "x")
        guard dimensions.count == 2, let width = Int(dimensions[0]), let height = Int(dimensions[1]) else {
            return nil
        }
        let refresh = parts.count > 1 ? Int(parts[1]) ?? 60 : 60
        let modes = DisplaySupport.modes(of: screen)
        if let exact = modes.first(where: { $0.width == width && $0.height == height && $0.refresh == refresh }) {
            return exact
        }
        return modes.first { $0.width == width && $0.height == height }
    }

    private func printScreenReport() {
        print("RokidCast screens")
        for (index, screen) in NSScreen.screens.enumerated() {
            let id = DisplaySupport.id(of: screen)
            let current = DisplaySupport.currentMode(of: screen)?.label ?? "?"
            print("[\(index)] \(screen.localizedName)  \(current)  id=\(id) builtin=\(DisplaySupport.isBuiltin(screen)) main=\(CGDisplayIsMain(id) != 0)")
            let modes = DisplaySupport.modes(of: screen).map(\.label).joined(separator: ", ")
            print("     modes: \(modes)")
        }
    }

    private func showScreenPermissionAlert() {
        let alert = NSAlert()
        alert.messageText = L10n.s("需要屏幕录制权限")
        alert.informativeText = L10n.s("系统设置 → 隐私与安全性 → 屏幕录制，勾选 RokidCast（或启动它的终端），然后重试。")
        alert.addButton(withTitle: L10n.s("打开设置"))
        alert.addButton(withTitle: L10n.s("取消"))
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
        }
    }

    private func showAlert(_ title: String, _ message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: L10n.s("好"))
        alert.runModal()
    }
}

extension NSColor {
    convenience init?(hex: String) {
        var value = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("#") { value.removeFirst() }
        guard value.count == 6, let number = UInt32(value, radix: 16) else { return nil }
        self.init(srgbRed: CGFloat((number >> 16) & 0xFF) / 255,
                  green: CGFloat((number >> 8) & 0xFF) / 255,
                  blue: CGFloat(number & 0xFF) / 255,
                  alpha: 1)
    }
}
