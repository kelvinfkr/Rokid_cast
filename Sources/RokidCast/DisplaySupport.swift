import AppKit
import CoreGraphics

struct DisplayModeInfo: Hashable {
    let width: Int
    let height: Int
    let refresh: Int

    var label: String { "\(width) × \(height) · \(refresh) Hz" }
    var pixels: Int { width * height }
}

enum DisplaySupport {
    static func id(of screen: NSScreen) -> CGDirectDisplayID {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    static func isBuiltin(_ screen: NSScreen) -> Bool {
        CGDisplayIsBuiltin(id(of: screen)) != 0
    }

    static func isRokid(_ screen: NSScreen) -> Bool {
        screen.localizedName.lowercased().contains("rokid")
    }

    /// The glasses when present, otherwise the first active external display.
    static var glasses: NSScreen? {
        if let rokid = NSScreen.screens.first(where: isRokid) { return rokid }
        return NSScreen.screens.first { !isBuiltin($0) && CGDisplayIsActive(id(of: $0)) != 0 }
    }

    static func currentMode(of screen: NSScreen) -> DisplayModeInfo? {
        guard let mode = CGDisplayCopyDisplayMode(id(of: screen)) else { return nil }
        return DisplayModeInfo(width: mode.width, height: mode.height,
                               refresh: Int(mode.refreshRate.rounded()))
    }

    static func modes(of screen: NSScreen) -> [DisplayModeInfo] {
        guard let cgModes = CGDisplayCopyAllDisplayModes(id(of: screen), nil) as? [CGDisplayMode] else {
            return []
        }
        var seen = Set<DisplayModeInfo>()
        for mode in cgModes {
            seen.insert(DisplayModeInfo(width: mode.width, height: mode.height,
                                        refresh: Int(mode.refreshRate.rounded())))
        }
        return seen.sorted {
            if $0.pixels != $1.pixels { return $0.pixels > $1.pixels }
            return $0.refresh > $1.refresh
        }
    }

    @discardableResult
    static func apply(_ target: DisplayModeInfo, to screen: NSScreen) -> Bool {
        let displayID = id(of: screen)
        guard let cgModes = CGDisplayCopyAllDisplayModes(displayID, nil) as? [CGDisplayMode],
              let mode = cgModes.first(where: {
                  $0.width == target.width && $0.height == target.height &&
                  Int($0.refreshRate.rounded()) == target.refresh
              }) else {
            return false
        }

        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else { return false }
        let configured = CGConfigureDisplayWithDisplayMode(config, displayID, mode, nil)
        let committed = CGCompleteDisplayConfiguration(config, .permanently)
        return configured == .success && committed == .success
    }
}
