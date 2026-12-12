import AVFoundation
import CoreML
import CoreGraphics
import AppKit
import Foundation

// usage: swift depth_frames.swift <video> <outdir> [maxFrames]
let arguments = CommandLine.arguments
guard arguments.count >= 3 else {
    print("usage: depth_frames.swift <video> <outdir> [maxFrames]")
    exit(2)
}
let videoURL = URL(fileURLWithPath: arguments[1])
let outDir = URL(fileURLWithPath: arguments[2])
let maxFrames = arguments.count > 3 ? Int(arguments[3]) ?? 300 : 300
try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

let bundled = URL(fileURLWithPath: "Resources/DepthAnythingV2Small.mlmodelc")
let compiled: URL
if FileManager.default.fileExists(atPath: bundled.path) {
    compiled = bundled
} else {
    compiled = try MLModel.compileModel(at: URL(fileURLWithPath: "/tmp/DepthAnythingV2SmallF16.mlpackage"))
}
let config = MLModelConfiguration()
config.computeUnits = .cpuAndGPU
let model = try MLModel(contentsOf: compiled, configuration: config)

let asset = AVURLAsset(url: videoURL)
guard let track = asset.tracks(withMediaType: .video).first else {
    print("no video track")
    exit(1)
}
let width = Int(track.naturalSize.width)
let height = Int(track.naturalSize.height)
let fps = track.nominalFrameRate
print("video \(width)x\(height) \(String(format: "%.1f", fps))fps")

let reader = try AVAssetReader(asset: asset)
let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
])
output.alwaysCopiesSampleData = false
reader.add(output)
reader.startReading()

let ciContext = CIContext(options: [.useSoftwareRenderer: false])
let colorSpace = CGColorSpaceCreateDeviceRGB()

func squareBuffer(_ image: CGImage, _ size: Int) -> CVPixelBuffer {
    var buffer: CVPixelBuffer?
    CVPixelBufferCreate(kCFAllocatorDefault, size, size, kCVPixelFormatType_32BGRA,
                        [kCVPixelBufferCGImageCompatibilityKey: true,
                         kCVPixelBufferCGBitmapContextCompatibilityKey: true] as CFDictionary, &buffer)
    let result = buffer!
    CVPixelBufferLockBaseAddress(result, [])
    let context = CGContext(data: CVPixelBufferGetBaseAddress(result), width: size, height: size,
                            bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(result),
                            space: colorSpace,
                            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    context.interpolationQuality = .medium
    context.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
    CVPixelBufferUnlockBaseAddress(result, [])
    return result
}

func saveJPEG(_ image: CGImage, to url: URL, quality: CGFloat = 0.85) {
    let rep = NSBitmapImageRep(cgImage: image)
    if let data = rep.representation(using: .jpeg, properties: [.compressionFactor: quality]) {
        try? data.write(to: url)
    }
}

// Warm-up: the first GPU prediction pays the model-load cost.
var warmBuffer: CVPixelBuffer?
CVPixelBufferCreate(kCFAllocatorDefault, 518, 518, kCVPixelFormatType_32BGRA,
                    [kCVPixelBufferCGImageCompatibilityKey: true] as CFDictionary, &warmBuffer)
if let warm = warmBuffer {
    CVPixelBufferLockBaseAddress(warm, [])
    memset(CVPixelBufferGetBaseAddress(warm), 128, CVPixelBufferGetDataSize(warm))
    CVPixelBufferUnlockBaseAddress(warm, [])
    _ = try? model.prediction(from: try MLDictionaryFeatureProvider(dictionary: [
        "image": MLFeatureValue(pixelBuffer: warm),
    ]))
}

var index = 0
let startTime = CFAbsoluteTimeGetCurrent()
var depthTimes: [Double] = []

while let sample = output.copyNextSampleBuffer(), index < maxFrames {
    guard let pixelBuffer = CMSampleBufferGetImageBuffer(sample) else { continue }
    let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
    guard let cgImage = ciContext.createCGImage(ciImage, from: ciImage.extent) else { continue }

    saveJPEG(cgImage, to: outDir.appendingPathComponent(String(format: "color_%04d.jpg", index)))

    let input = squareBuffer(cgImage, 518)
    let provider = try MLDictionaryFeatureProvider(dictionary: [
        "image": MLFeatureValue(pixelBuffer: input),
    ])
    let start = CFAbsoluteTimeGetCurrent()
    let prediction = try model.prediction(from: provider)
    depthTimes.append((CFAbsoluteTimeGetCurrent() - start) * 1000)

    guard let depth = prediction.featureValue(for: "depth")?.multiArrayValue else {
        print("no depth output")
        exit(1)
    }
    let rowStride = depth.strides[1].intValue
    let base = depth.dataPointer.assumingMemoryBound(to: UInt16.self)
    var floats = [Float](repeating: 0, count: 518 * 518)
    for y in 0..<518 {
        let row = base.advanced(by: y * rowStride)
        for x in 0..<518 {
            floats[y * 518 + x] = Float(Float16(bitPattern: row[x]))
        }
    }
    floats.withUnsafeBytes { data in
        try? Data(data).write(to: outDir.appendingPathComponent(String(format: "depth_%04d.f32", index)))
    }

    index += 1
    if index % 30 == 0 {
        let avg = depthTimes.suffix(30).reduce(0, +) / Double(min(30, depthTimes.count))
        print("frame \(index) depth avg \(String(format: "%.1f", avg)) ms")
    }
}

let total = CFAbsoluteTimeGetCurrent() - startTime
print("done \(index) frames in \(String(format: "%.1f", total))s -> \(outDir.path)")
