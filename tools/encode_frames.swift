// Encode a PNG sequence into an H.264 MP4 with AVAssetWriter.
// usage: swift encode_frames.swift <frames_dir> <fps> <output.mp4> [width] [height]
import AppKit
import AVFoundation

let arguments = CommandLine.arguments
guard arguments.count >= 4 else {
    print("usage: encode_frames.swift <frames_dir> <fps> <output.mp4> [width] [height]")
    exit(2)
}

let framesDir = arguments[1]
let fps = Int32(arguments[2]) ?? 30
let outputPath = arguments[3]
let width = arguments.count > 4 ? Int(arguments[4]) ?? 1920 : 1920
let height = arguments.count > 5 ? Int(arguments[5]) ?? 1080 : 1080

let names = try FileManager.default.contentsOfDirectory(atPath: framesDir)
    .filter { $0.hasSuffix(".png") }
    .sorted()
guard !names.isEmpty else {
    print("no PNG frames in \(framesDir)")
    exit(1)
}

let url = URL(fileURLWithPath: outputPath)
try? FileManager.default.removeItem(at: url)

let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
let settings: [String: Any] = [
    AVVideoCodecKey: AVVideoCodecType.h264,
    AVVideoWidthKey: width,
    AVVideoHeightKey: height,
    AVVideoCompressionPropertiesKey: [
        AVVideoAverageBitRateKey: 12_000_000,
        AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
        AVVideoMaxKeyFrameIntervalKey: 60,
    ],
]
let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
input.expectsMediaDataInRealTime = false
let adaptor = AVAssetWriterInputPixelBufferAdaptor(
    assetWriterInput: input,
    sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: width,
        kCVPixelBufferHeightKey as String: height,
    ])
writer.add(input)
guard writer.startWriting() else {
    print("startWriting failed: \(writer.error?.localizedDescription ?? "?")")
    exit(1)
}
writer.startSession(atSourceTime: .zero)

let colorSpace = CGColorSpaceCreateDeviceRGB()
let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue

for (index, name) in names.enumerated() {
    while !input.isReadyForMoreMediaData {
        usleep(2000)
    }
    let path = (framesDir as NSString).appendingPathComponent(name)
    guard let image = NSImage(contentsOfFile: path) else {
        print("cannot read \(path)")
        exit(1)
    }
    var rect = CGRect(x: 0, y: 0, width: width, height: height)
    guard let cgImage = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) else {
        print("cannot decode \(path)")
        exit(1)
    }
    guard let pool = adaptor.pixelBufferPool else {
        print("no pixel buffer pool")
        exit(1)
    }
    var buffer: CVPixelBuffer?
    CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
    guard let pixelBuffer = buffer else {
        print("cannot allocate pixel buffer")
        exit(1)
    }

    CVPixelBufferLockBaseAddress(pixelBuffer, [])
    if let context = CGContext(data: CVPixelBufferGetBaseAddress(pixelBuffer),
                               width: width,
                               height: height,
                               bitsPerComponent: 8,
                               bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer),
                               space: colorSpace,
                               bitmapInfo: bitmapInfo) {
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
    }
    CVPixelBufferUnlockBaseAddress(pixelBuffer, [])

    let time = CMTime(value: Int64(index), timescale: fps)
    if !adaptor.append(pixelBuffer, withPresentationTime: time) {
        print("append failed at \(index): \(writer.error?.localizedDescription ?? "?")")
        exit(1)
    }
    if index % 30 == 0 {
        print("encoded \(index)/\(names.count)")
    }
}

input.markAsFinished()
let semaphore = DispatchSemaphore(value: 0)
writer.finishWriting { semaphore.signal() }
semaphore.wait()

if writer.status == .completed {
    print("done: \(url.path)  frames=\(names.count)  fps=\(fps)  \(width)x\(height)")
    exit(0)
} else {
    print("finish failed: \(writer.error?.localizedDescription ?? "?")")
    exit(1)
}
