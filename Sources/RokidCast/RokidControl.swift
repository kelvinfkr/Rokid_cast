import Foundation

/// Talks to the glasses MCU through the bundled `rokid3d` helper
/// (vendor USB control requests: 0x40/0x01, wIndex 1, wValue = display mode).
enum RokidControl {
    static let mode2D: UInt16 = 0
    static let modeFullSBS: UInt16 = 1
    static let modeHalfSBS: UInt16 = 2

    static func helperURL() -> URL? {
        if let url = Bundle.main.url(forResource: "rokid3d", withExtension: nil) {
            return url
        }
        let beside = Bundle.main.bundleURL
            .deletingLastPathComponent()
            .appendingPathComponent("rokid3d")
        if FileManager.default.isExecutableFile(atPath: beside.path) { return beside }
        let local = URL(fileURLWithPath: "/tmp/rokid3d")
        if FileManager.default.isExecutableFile(atPath: local.path) { return local }
        return nil
    }

    @discardableResult
    static func run(_ arguments: [String]) -> String? {
        guard let url = helperURL() else { return nil }
        let process = Process()
        process.executableURL = url
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
        } catch {
            return nil
        }
        process.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    static func setDisplayMode(_ mode: UInt16) -> Bool {
        guard let output = run(["set", String(mode)]) else { return false }
        return output.contains("kr=0x0")
    }

    static func displayMode() -> UInt16? {
        guard let output = run(["get"]),
              let range = output.range(of: "mode=") else { return nil }
        let rest = output[range.upperBound...]
        let digits = rest.prefix { $0.isNumber }
        return UInt16(digits)
    }
}
