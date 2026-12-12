import AppKit
import AVFoundation

// MARK: - Test pattern

final class TestPatternView: NSView {
    private let deviceLine: String
    private let modeLine: String
    private var timer: Timer?
    private var phase: CGFloat = 0
    private var frames = 0

    init(device: String, mode: String) {
        self.deviceLine = device
        self.modeLine = mode
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { stop() } else { start() }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.phase += 1.0 / 30.0
            self.frames += 1
            self.needsDisplay = true
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    override func draw(_ dirtyRect: NSRect) {
        let b = bounds
        NSColor.black.setFill()
        b.fill()

        // 75% colour bars (top 16%)
        let barsHeight = b.height * 0.16
        let barWidth = b.width / 7
        let bars: [NSColor] = [
            NSColor(white: 0.75, alpha: 1), .yellow, .cyan, .green, .magenta, .red, .blue,
        ]
        for (index, color) in bars.enumerated() {
            color.setFill()
            NSRect(x: CGFloat(index) * barWidth, y: 0,
                   width: barWidth + 1, height: barsHeight).fill()
        }

        // Greyscale steps (16% – 23%)
        let steps = 8
        let stepHeight = b.height * 0.07
        for index in 0..<steps {
            let value = CGFloat(index) / CGFloat(steps - 1)
            NSColor(white: value, alpha: 1).setFill()
            NSRect(x: CGFloat(index) * b.width / CGFloat(steps), y: barsHeight,
                   width: b.width / CGFloat(steps) + 1, height: stepHeight).fill()
        }

        // Gradient ramp (23% – 27%)
        let rampY = barsHeight + stepHeight
        let rampHeight = b.height * 0.04
        let columns = 256
        for index in 0..<columns {
            let value = CGFloat(index) / CGFloat(columns - 1)
            NSColor(white: value, alpha: 1).setFill()
            NSRect(x: CGFloat(index) * b.width / CGFloat(columns), y: rampY,
                   width: b.width / CGFloat(columns) + 1, height: rampHeight).fill()
        }

        // Grid
        let gridTop = rampY + rampHeight + b.height * 0.02
        let gridBottom = b.height * 0.87
        NSColor(white: 0.05, alpha: 1).setFill()
        NSRect(x: 0, y: gridTop, width: b.width, height: gridBottom - gridTop).fill()

        let step: CGFloat = b.width >= 1600 ? 160 : 120
        var x = step
        while x < b.width {
            let path = NSBezierPath()
            path.move(to: NSPoint(x: x, y: gridTop))
            path.line(to: NSPoint(x: x, y: gridBottom))
            path.lineWidth = 1
            (x.truncatingRemainder(dividingBy: step * 4) == 0
                ? NSColor(white: 1, alpha: 0.28)
                : NSColor(white: 1, alpha: 0.09)).setStroke()
            path.stroke()
            x += step
        }
        var y = gridTop + step
        while y < gridBottom {
            let path = NSBezierPath()
            path.move(to: NSPoint(x: 0, y: y))
            path.line(to: NSPoint(x: b.width, y: y))
            path.lineWidth = 1
            (y.truncatingRemainder(dividingBy: step * 4) == 0
                ? NSColor(white: 1, alpha: 0.28)
                : NSColor(white: 1, alpha: 0.09)).setStroke()
            path.stroke()
            y += step
        }

        // Centre cross-hair
        let cx = b.midX, cy = (gridTop + gridBottom) / 2
        let cross = NSBezierPath()
        cross.move(to: NSPoint(x: cx - 60, y: cy))
        cross.line(to: NSPoint(x: cx + 60, y: cy))
        cross.move(to: NSPoint(x: cx, y: cy - 60))
        cross.line(to: NSPoint(x: cx, y: cy + 60))
        cross.lineWidth = 2
        NSColor.systemRed.withAlphaComponent(0.9).setStroke()
        cross.stroke()
        let circle = NSBezierPath(ovalIn: NSRect(x: cx - 6, y: cy - 6, width: 12, height: 12))
        NSColor.systemRed.setFill()
        circle.fill()

        // Corner brackets
        let inset: CGFloat = 18
        let arm: CGFloat = 34
        let corners = NSBezierPath()
        corners.move(to: NSPoint(x: inset, y: inset + arm)); corners.line(to: NSPoint(x: inset, y: inset))
        corners.line(to: NSPoint(x: inset + arm, y: inset))
        corners.move(to: NSPoint(x: b.width - inset - arm, y: inset)); corners.line(to: NSPoint(x: b.width - inset, y: inset))
        corners.line(to: NSPoint(x: b.width - inset, y: inset + arm))
        corners.move(to: NSPoint(x: b.width - inset, y: b.height - inset - arm)); corners.line(to: NSPoint(x: b.width - inset, y: b.height - inset))
        corners.line(to: NSPoint(x: b.width - inset - arm, y: b.height - inset))
        corners.move(to: NSPoint(x: inset + arm, y: b.height - inset)); corners.line(to: NSPoint(x: inset, y: b.height - inset))
        corners.line(to: NSPoint(x: inset, y: b.height - inset - arm))
        corners.lineWidth = 2
        NSColor(white: 1, alpha: 0.8).setStroke()
        corners.stroke()

        // Moving sweep line
        let sweepX = (phase * 160).truncatingRemainder(dividingBy: b.width)
        let sweep = NSBezierPath()
        sweep.move(to: NSPoint(x: sweepX, y: 0))
        sweep.line(to: NSPoint(x: sweepX, y: b.height * 0.87))
        sweep.lineWidth = 3
        NSColor(white: 1, alpha: 0.85).setStroke()
        sweep.stroke()

        // Info band
        let bandY = b.height * 0.87
        NSColor(white: 0.03, alpha: 1).setFill()
        NSRect(x: 0, y: bandY, width: b.width, height: b.height - bandY).fill()
        NSColor(white: 1, alpha: 0.25).setFill()
        NSRect(x: 0, y: bandY, width: b.width, height: 1).fill()

        let base = max(13, b.width / 85)
        let mono = NSFont.monospacedSystemFont(ofSize: base, weight: .medium)
        let small = NSFont.monospacedSystemFont(ofSize: max(11, base * 0.78), weight: .regular)
        let titleAttrs: [NSAttributedString.Key: Any] = [.font: mono, .foregroundColor: NSColor.white]
        let subAttrs: [NSAttributedString.Key: Any] = [.font: small, .foregroundColor: NSColor(white: 0.7, alpha: 1)]

        ("ROKIDCAST  ·  " + deviceLine as NSString).draw(
            at: NSPoint(x: 24, y: bandY + 14), withAttributes: titleAttrs)
        (modeLine as NSString).draw(
            at: NSPoint(x: 24, y: bandY + 14 + base * 1.6), withAttributes: subAttrs)

        let right = "\(L10n.s("ESC 退出"))   ·   frames \(frames)"
        let rightSize = (right as NSString).size(withAttributes: subAttrs)
        (right as NSString).draw(
            at: NSPoint(x: b.width - rightSize.width - 24, y: bandY + 14), withAttributes: subAttrs)
    }
}

// MARK: - Image

final class ImageCastView: NSView {
    init(image: NSImage) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor

        let imageView = NSImageView()
        imageView.image = image
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(imageView)
        NSLayoutConstraint.activate([
            imageView.leadingAnchor.constraint(equalTo: leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: trailingAnchor),
            imageView.topAnchor.constraint(equalTo: topAnchor),
            imageView.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

// MARK: - Video

final class VideoCastView: NSView {
    private let playerLayer: AVPlayerLayer

    init(player: AVPlayer, fill: Bool = false) {
        playerLayer = AVPlayerLayer(player: player)
        playerLayer.videoGravity = fill ? .resize : .resizeAspect
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.addSublayer(playerLayer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layout() {
        super.layout()
        playerLayer.frame = bounds
    }
}

// MARK: - Text

final class TextCastView: NSView {
    private let text: String

    init(text: String) {
        self.text = text
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill()
        bounds.fill()
        guard !text.isEmpty else { return }

        let area = bounds.insetBy(dx: bounds.width * 0.08, dy: bounds.height * 0.10)
        var size = min(bounds.height * 0.32, 280)
        var attributes: [NSAttributedString.Key: Any] = [:]
        var measured = NSSize.zero

        while size > 18 {
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .center
            paragraph.lineBreakMode = .byWordWrapping
            attributes = [
                .font: NSFont.systemFont(ofSize: size, weight: .semibold),
                .foregroundColor: NSColor.white,
                .paragraphStyle: paragraph,
            ]
            measured = (text as NSString).boundingRect(
                with: NSSize(width: area.width, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: attributes).size
            if measured.height <= area.height { break }
            size -= 6
        }

        let rect = NSRect(x: area.minX, y: area.midY - measured.height / 2,
                          width: area.width, height: measured.height)
        (text as NSString).draw(in: rect, withAttributes: attributes)
    }
}

// MARK: - Solid colour

final class ColorCastView: NSView {
    private let color: NSColor

    init(color: NSColor) {
        self.color = color
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = color.cgColor
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ dirtyRect: NSRect) {
        color.setFill()
        bounds.fill()
    }
}


// MARK: - 3D hint banner

/// Draws the same hint once per eye half so it stays readable after 3D is on.
final class BannerView: NSView {
    private let text: String

    init(text: String) {
        self.text = text
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 22, weight: .medium),
            .foregroundColor: NSColor.white,
        ]
        let size = (text as NSString).size(withAttributes: attributes)
        let paddingX: CGFloat = 18
        let paddingY: CGFloat = 9
        let width = size.width + paddingX * 2
        let height = size.height + paddingY * 2
        let top: CGFloat = 26

        for centerX in [bounds.width * 0.25, bounds.width * 0.75] {
            let rect = NSRect(x: centerX - width / 2, y: top, width: width, height: height)
            NSColor.black.withAlphaComponent(0.65).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 10, yRadius: 10).fill()
            (text as NSString).draw(
                at: NSPoint(x: rect.minX + paddingX, y: rect.minY + paddingY),
                withAttributes: attributes)
        }
    }
}
