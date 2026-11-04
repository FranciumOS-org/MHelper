// SPDX-License-Identifier: GPL-2.0
// ROG laptop keyboards with Aura over USB HID (the N-KEY device), from user space:
// the packets of G-Helper's Aura.cs and AsusHid.cs. Used when the firmware has no
// TUF RGB device. Calls return at once; the writes happen on a queue of their own.
import Foundation
import IOKit.hid

final class AuraUSB {
    private static let vendor = 0x0b05
    private static let auraReport: UInt8 = 0x5d
    private static let inputReport: UInt8 = 0x5a
    private static let products: Set<Int> = [
        0x1a30, 0x1854, 0x1869, 0x1866, 0x19b6, 0x1822, 0x1837, 0x184a, 0x183d, 0x8502, 0x1807,
        0x17e0, 0x1abe, 0x1b4c, 0x1b6e, 0x1b2c, 0x8854, 0x1ce7, 0x1ce6, 0x1bf2, 0x1bf3, 0x1cd7,
        0x1cd8, 0x4b42,
    ]

    private struct Light { var mode, r, g, b, speed: Int }

    /// Called on the main thread after each write: nil, or what went wrong.
    var onResult: ((String?) -> Void)?

    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    private let queue = DispatchQueue(label: "org.franciumos.mhelper.aura")
    private let lock = NSLock()
    private var pendingLight: Light?
    private var pendingBrightness: Int?
    private var draining = false
    private var greeted = false

    init() {
        let match: [String: Any] = [kIOHIDVendorIDKey as String: AuraUSB.vendor]
        IOHIDManagerSetDeviceMatching(manager, match as CFDictionary)
        IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    /// True when this laptop has a keyboard that takes Aura packets.
    var available: Bool { !devices(withReport: AuraUSB.auraReport).isEmpty }

    /// `mode` is the firmware's number (the same as TUF RGB), `speed` 0-2.
    func setLight(mode: Int, r: Int, g: Int, b: Int, speed: Int) {
        enqueue { $0.pendingLight = Light(mode: mode, r: r, g: g, b: b, speed: speed) }
    }

    /// Level 0-3.
    func setBrightness(_ level: Int) {
        enqueue { $0.pendingBrightness = level }
    }

    /// The controller forgets the greeting over sleep (G-Helper greets it at each start).
    func forgetGreeting() {
        queue.async { self.greeted = false }
    }

    // MARK: - Queue

    /// Only the newest request counts, and writes are spaced out: every colour is
    /// committed to the controller, and dragging on the wheel asks for many.
    private func enqueue(_ change: (AuraUSB) -> Void) {
        lock.lock()
        change(self)
        let start = !draining
        draining = true
        lock.unlock()
        if start { queue.async { self.drain() } }
    }

    private func drain() {
        while true {
            lock.lock()
            let light = pendingLight, level = pendingBrightness
            pendingLight = nil
            pendingBrightness = nil
            if light == nil && level == nil {
                draining = false
                lock.unlock()
                return
            }
            lock.unlock()

            let error = write(light: light, level: level)
            DispatchQueue.main.async { self.onResult?(error) }
            Thread.sleep(forTimeInterval: 0.12)
        }
    }

    private func write(light: Light?, level: Int?) -> String? {
        var error: String?
        if !greeted || level != nil {
            let greeting = [AuraUSB.inputReport] + Array("ASUS Tech.Inc.".utf8)
            let packets = (greeted ? [] : [greeting]) +
                (level.map { [[AuraUSB.inputReport, 0xba, 0xc5, 0xc4, UInt8($0)]] } ?? [])
            for device in devices(withReport: AuraUSB.inputReport) {
                error = send(packets, to: device, type: kIOHIDReportTypeFeature) ?? error
            }
            if error == nil { greeted = true }
        }
        if let light {
            let packets = [AuraUSB.lightPacket(light), [AuraUSB.auraReport, 0xb5, 0, 0, 0], [AuraUSB.auraReport, 0xb4]]
            for device in devices(withReport: AuraUSB.auraReport) {
                // G-Helper writes these as output reports; some models only have the feature report.
                if send(packets, to: device, type: kIOHIDReportTypeOutput) != nil {
                    error = send(packets, to: device, type: kIOHIDReportTypeFeature) ?? error
                }
            }
        }
        return error
    }

    private static func lightPacket(_ l: Light) -> [UInt8] {
        let speeds: [UInt8] = [0xe1, 0xeb, 0xf5]
        let (r, g, b) = (UInt8(l.r), UInt8(l.g), UInt8(l.b))
        let flag: UInt8 = l.r == 0 && l.g == 0 && l.b == 0 ? 0xff : (l.mode == 1 ? 0x01 : 0x00)
        return [auraReport, 0xb3, 0x00, UInt8(l.mode), r, g, b, speeds[l.speed], 0x00, flag, r, g, b, 0, 0, 0, 0]
    }

    // MARK: - HID

    private func devices(withReport id: UInt8) -> [IOHIDDevice] {
        guard let set = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> else { return [] }
        return set.filter { device in
            guard let pid = IOHIDDeviceGetProperty(device, kIOHIDProductIDKey as CFString) as? Int,
                  AuraUSB.products.contains(pid),
                  let elements = IOHIDDeviceCopyMatchingElements(device, nil, IOOptionBits(kIOHIDOptionsTypeNone))
                    as? [IOHIDElement] else { return false }
            return elements.contains {
                IOHIDElementGetType($0) == kIOHIDElementTypeFeature && IOHIDElementGetReportID($0) == UInt32(id)
            }
        }
    }

    /// Reports start with their ID and are padded to the device's report size.
    private func send(_ packets: [[UInt8]], to device: IOHIDDevice, type: IOHIDReportType) -> String? {
        let opened = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
        guard opened == kIOReturnSuccess else {
            return String(format: "Could not open the keyboard (0x%x)", opened)
        }
        defer { IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone)) }

        let key = type == kIOHIDReportTypeFeature ? kIOHIDMaxFeatureReportSizeKey : kIOHIDMaxOutputReportSizeKey
        let size = IOHIDDeviceGetProperty(device, key as CFString) as? Int ?? 64
        for packet in packets {
            var report = packet + [UInt8](repeating: 0, count: max(0, size - packet.count))
            let r = IOHIDDeviceSetReport(device, type, CFIndex(packet[0]), &report, report.count)
            if r != kIOReturnSuccess { return String(format: "Keyboard write failed (0x%x)", r) }
        }
        return nil
    }
}
