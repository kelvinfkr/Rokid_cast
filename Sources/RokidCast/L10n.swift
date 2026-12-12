import Foundation

enum AppLanguage: String {
    case system
    case chinese
    case english

    private static let key = "RokidCastLanguage"

    static var current: AppLanguage {
        get { AppLanguage(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .system }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: key) }
    }

    static var effective: AppLanguage {
        switch current {
        case .chinese, .english:
            return current
        case .system:
            let preferred = Locale.preferredLanguages.first ?? "en"
            return preferred.hasPrefix("zh") ? .chinese : .english
        }
    }

    var menuTitle: String {
        switch self {
        case .system: return "跟随系统 / System"
        case .chinese: return "中文"
        case .english: return "English"
        }
    }
}

enum L10n {
    static func s(_ chinese: String) -> String {
        AppLanguage.effective == .chinese ? chinese : (english[chinese] ?? chinese)
    }

    static func f(_ chinese: String, _ arguments: CVarArg...) -> String {
        String(format: s(chinese), arguments: arguments)
    }

    private static let english: [String: String] = [
        "测试图": "Test pattern",
        "图片": "Image",
        "视频": "Video",
        "3D（左右）": "3D (SBS)",
        "头动 3D": "Head 3D",
        "游戏视角": "Game view",
        "2D→3D 实时": "2D→3D live",
        "屏幕 3D 实时": "Screen 3D live",
        "文字": "Text",
        "纯色": "Solid colour",
        "关于 RokidCast": "About RokidCast",
        "停止投屏": "Stop casting",
        "切回 2D": "Back to 2D",
        "退出 RokidCast": "Quit RokidCast",
        "RokidCast · 投到 Rokid Max": "RokidCast · Cast to Rokid Max",
        "把选定的内容全屏投到 Rokid Max 眼镜上": "Cast the selected content full-screen to Rokid Max",
        "正在检测…": "Detecting…",
        "刷新": "Refresh",
        "应用": "Apply",
        "自动切 3D（SBS）": "Auto 3D (SBS)",
        "选择图片…": "Choose image…",
        "未选择": "None",
        "文件": "File",
        "输入要投屏的文字…": "Text to cast…",
        "颜色": "Colour",
        "点击色块选择颜色": "Click the swatch to choose",
        "开始投屏": "Start casting",
        "停止": "Stop",
        "投屏时按 ESC 或 ⌘. 退出；控制面板会留在后台。": "Press ESC or ⌘. to stop; the panel stays in the background.",
        "显示器": "Display",
        "分辨率": "Resolution",
        "内容": "Content",
        "未找到可用显示器": "No display found",
        "已连接：%@": "Connected: %@",
        "当前屏幕：%@（未检测到 Rokid）": "Current display: %@ (no Rokid detected)",
        "当前 %@ · 可用上限 %@": "Current %@ · max %@",
        "已切换到 %@。": "Switched to %@.",
        "切换失败": "Switch failed",
        "无法把显示器切到 %@。": "Could not switch the display to %@.",
        "选择 3D 视频…": "Choose 3D video…",
        "选择 2D 视频…": "Choose 2D video…",
        "选择视频…": "Choose video…",
        "SBS：开始投屏后自动切 3D，停止自动回 2D；失败时长按亮度键约 2 秒。": "SBS: auto-switches to 3D on start and back to 2D on stop; if it fails, hold the brightness button for ~2 s.",
        "头动 3D：戴上后左右转头换视角；R 重置，ESC 退出。": "Head 3D: turn your head to change the viewpoint; R resets, ESC exits.",
        "游戏视角：第一人称无限隧道，头动看四周；R 重置，ESC 退出。": "Game view: endless first-person tunnel; look around with your head; R resets, ESC exits.",
        "2D→3D 实时：普通视频实时深度转 SBS；[ ] 调强度，ESC 退出。": "2D→3D live: real-time depth to SBS for ordinary videos; [ ] adjusts strength, ESC exits.",
        "屏幕 3D：实时抓屏转 3D；首次需屏幕录制权限，[ ] 调强度。": "Screen 3D: live screen to 3D; screen-recording permission is required the first time; [ ] adjusts strength.",
        "没有可用的显示器": "No display available",
        "请先连接 Rokid Max。": "Connect Rokid Max first.",
        "请选择图片": "Choose an image",
        "先点击“选择图片…”再开始投屏。": "Click “Choose image…” before starting.",
        "请选择视频": "Choose a video",
        "先选择要播放的视频文件。": "Choose a video file to play first.",
        "请输入文字": "Enter some text",
        "文字内容不能为空。": "Text cannot be empty.",
        "无法读取 IMU": "Cannot read the IMU",
        "请确认 Rokid Max 已连接，且没有其他程序独占 HID。": "Make sure Rokid Max is connected and no other app owns the HID device.",
        "SBS 3D · 自动切换中；若未生效请长按亮度键 2 秒": "SBS 3D · switching automatically; if nothing happens, hold the brightness button for 2 s",
        "屏幕 3D · 抓 Mac 屏投到眼镜 · 在 Mac 屏上正常操作 · ESC 退出": "Screen 3D · casting the Mac screen to the glasses · work normally on the Mac screen · ESC exits",
        "单屏：仅观看，无法准确点击 · 开盖/接副屏后可边操作边看 · ESC 退出": "Single display: view only, clicks won't match · open the lid or add a display to work and watch · ESC exits",
        "2D→3D 实时 · 模型预热约 7 秒 · [ ] 调立体强度 · ESC 退出": "2D→3D live · model warms up for ~7 s · [ ] adjusts stereo strength · ESC exits",
        "头动看四周 · R 重置 · ESC 退出": "Look around with your head · R resets · ESC exits",
        "转头约 180° 看背面 · R 重置 · ESC 退出": "Turn ~180° to see the back · R resets · ESC exits",
        "已自动切到 SBS 3D；停止投屏会自动回 2D。": "Switched to SBS 3D automatically; stopping returns to 2D.",
        "自动切 3D 失败，请长按亮度键约 2 秒。": "Auto 3D failed; hold the brightness button for ~2 s.",
        "视角已重置。": "View reset.",
        "退出 3D (ESC)": "Exit 3D (ESC)",
        "已切回 2D。": "Back to 2D.",
        "切回 2D 失败，请长按亮度键。": "Could not switch back to 2D; hold the brightness button.",
        "重新投屏": "Cast again",
        "需要屏幕录制权限": "Screen Recording permission required",
        "系统设置 → 隐私与安全性 → 屏幕录制，勾选 RokidCast（或启动它的终端），然后重试。": "System Settings → Privacy & Security → Screen Recording, enable RokidCast (or the terminal that launched it), then retry.",
        "打开设置": "Open Settings",
        "取消": "Cancel",
        "好": "OK",
        "ESC 退出": "ESC to exit",
    ]
}
