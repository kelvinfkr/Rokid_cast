import AppKit
import AVFoundation
import CoreML
import CoreVideo
import Metal
import MetalKit
import QuartzCore
import ScreenCaptureKit

private struct DepthParams {
    var eye: Float
    var strength: Float
    var focus: Float
    var ready: Float
}

/// Real-time 2D -> Half-SBS conversion:
/// video frame + Depth Anything V2 depth -> Metal DIBR, two viewports.
final class DepthSBSView: MTKView, MTKViewDelegate, SCStreamOutput, SCStreamDelegate {
    private let player: AVPlayer
    private let videoOutput: AVPlayerItemVideoOutput
    private var endObserver: NSObjectProtocol?

    private var commandQueue: MTLCommandQueue?
    private var pipeline: MTLRenderPipelineState?
    private var textureCache: CVMetalTextureCache?
    private var colorTexture: MTLTexture?
    private var depthTexture: MTLTexture?
    private var cvColorTexture: CVMetalTexture?

    private let estimator: DepthEstimator?
    private let screenMode: Bool
    private let castDisplayID: CGDirectDisplayID
    private var screenStream: SCStream?
    private let screenQueue = DispatchQueue(label: "rokidcast.screen")
    private var latestScreenBuffer: CVPixelBuffer?
    private var lastScreenBuffer: CVPixelBuffer?
    private let screenLock = NSLock()
    private var strength: Float = 0.03
    private var renderFrames = 0
    private var depthFrames = 0
    private var lastStats = CACurrentMediaTime()

    private let shaderSource = """
    #include <metal_stdlib>
    using namespace metal;

    struct VOut {
        float4 position [[position]];
        float2 uv;
    };

    vertex VOut vmain(uint vid [[vertex_id]]) {
        float2 positions[3] = { float2(-1.0, -1.0), float2(3.0, -1.0), float2(-1.0, 3.0) };
        float2 uvs[3] = { float2(0.0, 1.0), float2(2.0, 1.0), float2(0.0, -1.0) };
        VOut out;
        out.position = float4(positions[vid], 0.0, 1.0);
        out.uv = uvs[vid];
        return out;
    }

    struct Params {
        float eye;
        float strength;
        float focus;
        float ready;
    };

    fragment float4 fmain(VOut in [[stage_in]],
                          texture2d<float> color [[texture(0)]],
                          texture2d<float> depth [[texture(1)]],
                          constant Params &p [[buffer(0)]]) {
        constexpr sampler s(coord::normalized, filter::linear, address::clamp_to_edge);
        float d = depth.sample(s, in.uv).r;
        float dn = clamp((d - 0.2) / 6.4, 0.0, 1.0);
        float disparity = (dn - 0.5) * p.strength * p.ready;
        float2 uv = float2(clamp(in.uv.x - p.eye * disparity, 0.0, 1.0), in.uv.y);
        float2 texel = float2(1.0 / float(color.get_width()), 1.0 / float(color.get_height()));
        float4 c = color.sample(s, uv);
        float4 l = color.sample(s, uv - float2(texel.x, 0.0));
        float4 r = color.sample(s, uv + float2(texel.x, 0.0));
        float4 sharp = c + (c - (l + r) * 0.5) * 0.45;
        return float4(clamp(sharp.rgb, 0.0, 1.0), c.a);
    }
    """

    init(videoURL: URL?, screen: Bool = false, castDisplayID: CGDirectDisplayID = 0) {
        screenMode = screen
        self.castDisplayID = castDisplayID
        player = videoURL.map { AVPlayer(url: $0) } ?? AVPlayer()
        videoOutput = AVPlayerItemVideoOutput(pixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        ])
        estimator = DepthEstimator()

        let device = MTLCreateSystemDefaultDevice()
        super.init(frame: .zero, device: device)

        colorPixelFormat = .bgra8Unorm
        framebufferOnly = true
        preferredFramesPerSecond = 60
        isPaused = false
        enableSetNeedsDisplay = false
        clearColor = MTLClearColorMake(0, 0, 0, 1)
        delegate = self

        guard let device else { return }
        commandQueue = device.makeCommandQueue()
        CVMetalTextureCacheCreate(nil, nil, device, nil, &textureCache)
        buildPipeline(device: device)
        buildDepthTexture(device: device)

        if !screen {
            if let item = player.currentItem {
                item.add(videoOutput)
            }
            endObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime, object: player.currentItem, queue: .main
            ) { [weak self] _ in
                self?.player.seek(to: .zero)
                self?.player.play()
            }
        }
    }

    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        stop()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { stop() } else { start() }
    }

    func start() {
        if screenMode {
            startScreenCapture()
        } else {
            player.play()
        }
    }

    func stop() {
        player.pause()
        if let screenStream {
            Task { try? await screenStream.stopCapture() }
            self.screenStream = nil
        }
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
    }

    private func startScreenCapture() {
        Task { @MainActor in
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false,
                                                                                 onScreenWindowsOnly: true)
                let others = content.displays.filter { $0.displayID != self.castDisplayID }
                let chosen = others.first(where: { CGDisplayIsBuiltin($0.displayID) != 0 })
                    ?? others.first
                    ?? content.displays.first
                guard let display = chosen else { return }
                let bundleID = Bundle.main.bundleIdentifier
                let appName = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String
                let excluded = content.windows.filter { window in
                    window.owningApplication?.bundleIdentifier == bundleID ||
                    window.owningApplication?.applicationName == appName
                }
                let filter = SCContentFilter(display: display, excludingWindows: excluded)
                let config = SCStreamConfiguration()
                let scale = min(1.0, 1920.0 / Double(display.width))
                config.width = Int(Double(display.width) * scale)
                config.height = Int(Double(display.height) * scale)
                config.pixelFormat = kCVPixelFormatType_32BGRA
                config.minimumFrameInterval = CMTime(value: 1, timescale: 60)
                config.queueDepth = 3
                config.showsCursor = false
                let stream = SCStream(filter: filter, configuration: config, delegate: self)
                try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: self.screenQueue)
                self.screenStream = stream
                try await stream.startCapture()
            } catch {
                let message = "screen capture failed: \(error)\n"
                FileHandle.standardError.write(message.data(using: .utf8)!)
            }
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
                of type: SCStreamOutputType) {
        guard type == .screen, let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        screenLock.lock()
        latestScreenBuffer = pixelBuffer
        screenLock.unlock()
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        let message = "screen stream stopped: \(error)\n"
        FileHandle.standardError.write(message.data(using: .utf8)!)
    }

    func adjustStrength(_ delta: Float) {
        strength = min(0.075, max(0.005, strength + delta))
    }

    private func buildPipeline(device: MTLDevice) {
        guard let library = try? device.makeLibrary(source: shaderSource, options: nil),
              let vertex = library.makeFunction(name: "vmain"),
              let fragment = library.makeFunction(name: "fmain") else {
            return
        }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = vertex
        descriptor.fragmentFunction = fragment
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        pipeline = try? device.makeRenderPipelineState(descriptor: descriptor)
    }

    private func buildDepthTexture(device: MTLDevice) {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r16Float, width: 518, height: 518, mipmapped: false)
        descriptor.usage = .shaderRead
        descriptor.storageMode = .shared
        depthTexture = device.makeTexture(descriptor: descriptor)
        if let depthTexture {
            let half = Float16(3.4).bitPattern
            let values = [UInt16](repeating: half, count: 518 * 518)
            values.withUnsafeBytes { raw in
                if let base = raw.baseAddress {
                    depthTexture.replace(region: MTLRegionMake2D(0, 0, 518, 518), mipmapLevel: 0,
                                         withBytes: base, bytesPerRow: 518 * 2)
                }
            }
        }
    }

    func draw(in view: MTKView) {
        guard let drawable = view.currentDrawable,
              let pass = view.currentRenderPassDescriptor else { return }

        updateColorTexture()
        if let depth = estimator?.takeNewDepth() {
            uploadDepth(depth)
            depthFrames += 1
        }
        renderFrames += 1
        let now = CACurrentMediaTime()
        if now - lastStats >= 2.0 {
            let elapsed = now - lastStats
            let line = String(format: "depth3d: render %.1f fps, depth %.1f fps\n", Double(renderFrames) / elapsed, Double(depthFrames) / elapsed)
            FileHandle.standardError.write(line.data(using: .utf8)!)
            renderFrames = 0
            depthFrames = 0
            lastStats = now
        }

        guard let commandQueue,
              let commandBuffer = commandQueue.makeCommandBuffer(),
              let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
            return
        }

        if let pipeline, let colorTexture, let depthTexture {
            encoder.setRenderPipelineState(pipeline)
            encoder.setFragmentTexture(colorTexture, index: 0)
            encoder.setFragmentTexture(depthTexture, index: 1)

            let width = Double(view.drawableSize.width)
            let height = Double(view.drawableSize.height)
            for eye in [Float(-1), Float(1)] {
                let viewport = MTLViewport(
                    originX: eye < 0 ? 0 : width / 2,
                    originY: 0,
                    width: width / 2,
                    height: height,
                    znear: 0, zfar: 1)
                encoder.setViewport(viewport)
                var params = DepthParams(eye: eye, strength: strength, focus: 0.5,
                                         ready: estimator?.isReady == true ? 1 : 0)
                encoder.setFragmentBytes(&params, length: MemoryLayout<DepthParams>.size, index: 0)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            }
        }

        encoder.endEncoding()
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    private func updateColorTexture() {
        guard let cache = textureCache else { return }
        let pixelBuffer: CVPixelBuffer?
        if screenMode {
            screenLock.lock()
            pixelBuffer = latestScreenBuffer
            latestScreenBuffer = nil
            screenLock.unlock()
        } else {
            let time = player.currentTime()
            if videoOutput.hasNewPixelBuffer(forItemTime: time) {
                pixelBuffer = videoOutput.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil)
            } else {
                pixelBuffer = nil
            }
        }
        guard let pixelBuffer else { return }
        var cvTexture: CVMetalTexture?
        CVMetalTextureCacheCreateTextureFromImage(
            nil, cache, pixelBuffer, nil, .bgra8Unorm,
            CVPixelBufferGetWidth(pixelBuffer), CVPixelBufferGetHeight(pixelBuffer), 0, &cvTexture)
        guard let cvTexture else { return }
        cvColorTexture = cvTexture
        colorTexture = CVMetalTextureGetTexture(cvTexture)
        if screenMode, let last = lastScreenBuffer, last === pixelBuffer { return }
        lastScreenBuffer = pixelBuffer
        estimator?.submit(pixelBuffer)
    }

    private func uploadDepth(_ depth: [UInt16]) {
        guard let depthTexture else { return }
        depth.withUnsafeBytes { raw in
            if let base = raw.baseAddress {
                depthTexture.replace(region: MTLRegionMake2D(0, 0, 518, 518), mipmapLevel: 0,
                                     withBytes: base, bytesPerRow: 518 * 2)
            }
        }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
}

/// Runs Depth Anything V2 Small on a background queue and keeps the newest depth map.
final class DepthEstimator {
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "rokidcast.depth", qos: .userInitiated)
    private var busy = false
    private var latest: [UInt16]?
    private(set) var isReady = false
    private var model: MLModel?
    private var inputBuffer: CVPixelBuffer?
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    init() {
        guard let url = DepthEstimator.modelURL() else { return }
        let config = MLModelConfiguration()
        config.computeUnits = .cpuAndGPU
        guard let model = try? MLModel(contentsOf: url, configuration: config) else { return }
        self.model = model
        queue.async { [weak self] in
            guard let self else { return }
            self.warmUp()
            DispatchQueue.main.async { self.isReady = true }
        }
    }

    static func modelURL() -> URL? {
        if let url = Bundle.main.url(forResource: "DepthAnythingV2Small", withExtension: "mlmodelc") {
            return url
        }
        let beside = Bundle.main.bundleURL.deletingLastPathComponent()
            .appendingPathComponent("DepthAnythingV2Small.mlmodelc")
        if FileManager.default.fileExists(atPath: beside.path) { return beside }
        return nil
    }

    private func makeInput() -> CVPixelBuffer? {
        if let inputBuffer { return inputBuffer }
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(kCFAllocatorDefault, 518, 518, kCVPixelFormatType_32BGRA,
                            [kCVPixelBufferCGImageCompatibilityKey: true,
                             kCVPixelBufferCGBitmapContextCompatibilityKey: true] as CFDictionary, &buffer)
        inputBuffer = buffer
        return buffer
    }

    private func warmUp() {
        guard let model, let input = makeInput() else { return }
        CVPixelBufferLockBaseAddress(input, [])
        memset(CVPixelBufferGetBaseAddress(input), 128, CVPixelBufferGetDataSize(input))
        CVPixelBufferUnlockBaseAddress(input, [])
        _ = try? model.prediction(from: try MLDictionaryFeatureProvider(dictionary: [
            "image": MLFeatureValue(pixelBuffer: input),
        ]))
    }

    func submit(_ pixelBuffer: CVPixelBuffer) {
        guard isReady else { return }
        queue.async { [weak self] in
            guard let self, !self.busy else { return }
            self.busy = true
            defer { self.busy = false }
            self.process(pixelBuffer)
        }
    }

    private func process(_ pixelBuffer: CVPixelBuffer) {
        guard let model, let input = makeInput() else { return }
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        guard let cgImage = ciContext.createCGImage(ciImage, from: ciImage.extent) else { return }

        CVPixelBufferLockBaseAddress(input, [])
        if let context = CGContext(
            data: CVPixelBufferGetBaseAddress(input),
            width: 518, height: 518, bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(input),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) {
            context.interpolationQuality = .medium
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: 518, height: 518))
        }
        CVPixelBufferUnlockBaseAddress(input, [])

        guard let prediction = try? model.prediction(from: try MLDictionaryFeatureProvider(dictionary: [
            "image": MLFeatureValue(pixelBuffer: input),
        ])), let depth = prediction.featureValue(for: "depth")?.multiArrayValue else {
            return
        }

        let rowStride = depth.strides[1].intValue
        let base = depth.dataPointer.assumingMemoryBound(to: UInt16.self)
        var values = [UInt16](repeating: 0, count: 518 * 518)
        for y in 0..<518 {
            let row = base.advanced(by: y * rowStride)
            for x in 0..<518 {
                values[y * 518 + x] = row[x]
            }
        }
        lock.lock()
        latest = values
        lock.unlock()
    }

    func takeNewDepth() -> [UInt16]? {
        lock.lock()
        defer { lock.unlock() }
        let value = latest
        latest = nil
        return value
    }
}
