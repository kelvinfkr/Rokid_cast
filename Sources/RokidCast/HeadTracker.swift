import Foundation
import IOKit.hid
import QuartzCore
import simd

/// Reads the glasses' LSM6DSR IMU from HID report 17 (RUB frame, m/s^2, rad/s)
/// and integrates it into a head orientation.
final class HeadTracker {
    private var manager: IOHIDManager?
    private var orientation = simd_quatf(angle: 0, axis: simd_float3(0, 1, 0))
    private var reference: simd_quatf?
    private var gyroBias = simd_float3.zero
    private var biasSum = simd_float3.zero
    private var biasCount = 0
    private let biasTarget = 60
    private var lastTime = CACurrentMediaTime()
    private(set) var isCalibrating = true

    func start() -> Bool {
        guard manager == nil else { return true }
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatching(manager, [
            kIOHIDVendorIDKey: 0x04D2,
            kIOHIDProductIDKey: 0x162F,
        ] as CFDictionary)

        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterInputReportCallback(manager, { context, _, _, _, _, report, length in
            guard let context else { return }
            let tracker = Unmanaged<HeadTracker>.fromOpaque(context).takeUnretainedValue()
            tracker.handle(report, length)
        }, context)

        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        guard IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
            return false
        }
        self.manager = manager
        reset()
        return true
    }

    func stop() {
        guard let manager else { return }
        IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        self.manager = nil
    }

    func reset() {
        orientation = simd_quatf(angle: 0, axis: simd_float3(0, 1, 0))
        reference = nil
        gyroBias = .zero
        biasSum = .zero
        biasCount = 0
        isCalibrating = true
        lastTime = CACurrentMediaTime()
    }

    func recenter() {
        reference = orientation
    }

    /// Head rotation relative to the last recenter, world space.
    func relativeOrientation() -> simd_quatf {
        guard let reference else { return simd_quatf(angle: 0, axis: simd_float3(0, 1, 0)) }
        return orientation * reference.inverse
    }

    /// Direction from the object towards the camera, in world space.
    func direction() -> simd_float3 {
        guard let reference else { return simd_float3(0, 0, -1) }
        let relative = orientation * reference.inverse
        var d = relative.act(simd_float3(0, 0, -1))
        d.y = max(-0.8, min(0.8, d.y))
        let length = simd_length(d)
        return length > 1e-5 ? d / length : simd_float3(0, 0, -1)
    }

    private func handle(_ report: UnsafeMutablePointer<UInt8>, _ length: CFIndex) {
        guard length >= 64, report[0] == 17 else { return }
        let bytes = UnsafeBufferPointer(start: report, count: length)
        let accel = simd_float3(f32(bytes, 9), f32(bytes, 13), f32(bytes, 17))
        let gyro = simd_float3(f32(bytes, 21), f32(bytes, 25), f32(bytes, 29))

        if isCalibrating {
            biasSum += gyro
            biasCount += 1
            lastTime = CACurrentMediaTime()
            if biasCount >= biasTarget {
                gyroBias = biasSum / Float(biasCount)
                isCalibrating = false
                reference = orientation
            }
            return
        }

        let now = CACurrentMediaTime()
        var dt = Float(now - lastTime)
        lastTime = now
        dt = min(max(dt, 0.001), 0.05)

        let rate = gyro - gyroBias
        let speed = simd_length(rate)
        if speed > 1e-5 {
            orientation = simd_normalize(simd_quatf(angle: speed * dt, axis: rate / speed) * orientation)
        }

        // Gravity correction for pitch/roll (yaw is left to the gyro).
        let gravity = simd_length(accel)
        if gravity > 8, gravity < 11 {
            let measuredUp = accel / gravity
            let bodyUp = orientation.inverse.act(simd_float3(0, 1, 0))
            let cosine = max(-1, min(1, simd_dot(bodyUp, measuredUp)))
            let error = acos(cosine)
            if error > 1e-4, error < 0.4 {
                var axis = simd_cross(bodyUp, measuredUp)
                if simd_length(axis) > 1e-5 {
                    axis = simd_normalize(axis)
                    let correction = simd_quatf(angle: error * 0.04, axis: axis)
                    orientation = simd_normalize(orientation * correction)
                }
            }
        }
    }

    private func f32(_ bytes: UnsafeBufferPointer<UInt8>, _ offset: Int) -> Float {
        let bits = UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
        return Float(bitPattern: bits)
    }
}
