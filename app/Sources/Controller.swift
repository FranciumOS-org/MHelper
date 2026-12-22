// SPDX-License-Identifier: GPL-2.0
// App state: what the user chose (saved), what the kext reports (polled).
import Foundation
import SwiftUI
import ServiceManagement

enum Policy: Int, CaseIterable, Identifiable {
    // Values are the kext API's (TUF/ROG order); the UI order is Silent → Turbo.
    case silent = 2, balanced = 0, turbo = 1
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .silent: return "Silent"
        case .balanced: return "Balanced"
        case .turbo: return "Turbo"
        }
    }
    var symbol: String {
        switch self {
        case .silent: return "leaf"
        case .balanced: return "scalemass"
        case .turbo: return "flame"
        }
    }
    static let uiOrder: [Policy] = [.silent, .balanced, .turbo]
}

enum Effect: Int, CaseIterable, Identifiable {
    // Firmware mode numbers (Linux kbd_rgb_mode)
    case staticColor = 0, breathe = 1, cycle = 2, strobe = 10
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .staticColor: return "Static"
        case .breathe: return "Breathing"
        case .cycle: return "Color cycle"
        case .strobe: return "Strobe"
        }
    }
}

@MainActor
final class Controller: ObservableObject {
    private let client = AsusClient()
    private let defaults = UserDefaults.standard
    private var pollTimer: Timer?
    private let aura = AuraUSB()
    /// Saved settings have gone to the kext; from now on the kext's state wins (Fn keys).
    private var applied = false

    @Published private(set) var status: AsusStatus?
    @Published private(set) var lastError: String?
    /// A USB Aura keyboard, used when the firmware has no TUF RGB device.
    @Published private(set) var auraAvailable = false
    @Published private(set) var auraError: String?

    // Saved settings. nil/absent = never chosen: the app leaves the hardware alone.
    @Published var policy: Policy? { didSet { save("policy", policy?.rawValue) } }
    @Published var kbdLevel: Int? { didSet { save("kbdLevel", kbdLevel) } }
    @Published var color: Color = .white { didSet { saveColor() } }
    @Published var effect: Effect = .staticColor { didSet { save("effect", effect.rawValue) } }
    @Published var speed: Int = 1 { didSet { save("speed", speed) } }
    @Published var colorChosen = false { didSet { defaults.set(colorChosen, forKey: "colorChosen") } }
    @Published var chargeLimit: Int? { didSet { save("chargeLimit", chargeLimit) } }
    @Published var lightsWhenAsleep = true { didSet { defaults.set(lightsWhenAsleep, forKey: "lightsWhenAsleep") } }
    @Published var fnLock: Bool? { didSet { save("fnLock", fnLock.map { $0 ? 1 : 0 }) } }
    @Published var optimalBrightness: Bool? { didSet { save("optimalBrightness", optimalBrightness.map { $0 ? 1 : 0 }) } }

    /// Plain panels and buttons instead of Liquid Glass (saved; StatusPanel rebuilds the panel).
    @Published var solidPanels: Bool = UserDefaults.standard.bool(forKey: "solidPanels") {
        didSet {
            defaults.set(solidPanels, forKey: "solidPanels")
            GlassSetting.solid = solidPanels
        }
    }
    /// The Eco switch is waiting for the firmware (the call can take seconds).
    @Published private(set) var ecoBusy = false

    @Published var launchAtLogin: Bool = SMAppService.mainApp.status == .enabled {
        didSet {
            do {
                if launchAtLogin { try SMAppService.mainApp.register() }
                else { try SMAppService.mainApp.unregister() }
            } catch {
                lastError = "Login item: \(error.localizedDescription)"
            }
        }
    }

    init() {
        policy = (defaults.object(forKey: "policy") as? Int).flatMap(Policy.init(rawValue:))
        kbdLevel = defaults.object(forKey: "kbdLevel") as? Int
        effect = Effect(rawValue: defaults.integer(forKey: "effect")) ?? .staticColor
        speed = (defaults.object(forKey: "speed") as? Int) ?? 1
        chargeLimit = defaults.object(forKey: "chargeLimit") as? Int
        colorChosen = defaults.bool(forKey: "colorChosen")
        GlassSetting.solid = solidPanels
        lightsWhenAsleep = (defaults.object(forKey: "lightsWhenAsleep") as? Bool) ?? true
        if let hex = defaults.string(forKey: "color"), let c = Color(hex: hex) { color = c }
        fnLock = (defaults.object(forKey: "fnLock") as? Int).map { $0 != 0 }
        optimalBrightness = (defaults.object(forKey: "optimalBrightness") as? Int).map { $0 != 0 }
        aura.onResult = { [weak self] error in self?.auraError = error }
        auraAvailable = aura.available
        refresh()
        applySaved()
        // The kext reapplies its own settings after wake; the USB keyboard is ours.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.applyAura() }
        }
    }

    private func save(_ key: String, _ value: Int?) {
        if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
    }

    private func saveColor() { defaults.set(color.hex, forKey: "color") }

    var features: Features { status?.features ?? [] }
    var hasRGB: Bool { features.contains(.rgb) || auraAvailable }
    var hasBrightness: Bool { features.contains(.kbdBacklight) || auraAvailable }
    /// Only the kext's TUF RGB has separate "show" and "keep" commands.
    var canSaveColor: Bool { features.contains(.rgb) }

    // MARK: - Kext calls

    private func attempt(_ body: () throws -> Void) {
        do {
            try body()
            lastError = nil
        } catch {
            lastError = "\(error)"
        }
    }

    func refresh() {
        let wasLoaded = status != nil
        do {
            status = try client.status()
            if lastError == AsusError.notLoaded.description { lastError = nil }
            followKext()
            // The driver came up after the app did (loaded by hand, or after a restart): send the saved choices now.
            if !wasLoaded { applySaved() }
        } catch {
            status = nil
            lastError = "\(error)"
        }
    }

    /// Fn keys change the mode, keyboard light and effect in the kext: show them, keep them.
    private func followKext() {
        guard applied, let s = status else { return }
        if let raw = s.thermalPolicy, let p = Policy(rawValue: Int(raw)), p != policy { policy = p }
        if let raw = s.kbdLevelSet, Int(raw) != kbdLevel { kbdLevel = Int(raw) }
        if let raw = s.rgbMode, let e = Effect(rawValue: Int(raw)), e != effect { effect = e }
        if let on = s.fnLock, on != fnLock { fnLock = on }
    }

    /// Reapply the user's choices (launch / login). Nothing the user never chose.
    func applySaved() {
        applyAura()
        guard status != nil else { return }
        // Curves first: setting the mode writes that mode's curves.
        let curveFans: [(Int32, Features)] = [(Int32(kAsusFanCPU), .cpuFanCurve), (Int32(kAsusFanGPU), .gpuFanCurve),
                                              (Int32(kAsusFanMid), .midFanCurve)]
        for (fan, feature) in curveFans where features.contains(feature) {
            for p in Policy.allCases {
                if let curve = savedCurve(fan: Int(fan), policy: p) { attempt { try client.setFanCurve(curve) } }
            }
        }
        if let p = policy, features.contains(.thermal) { attempt { try client.setThermal(p.rawValue) } }
        if let l = kbdLevel, features.contains(.kbdBacklight) { attempt { try client.setKbd(l) } }
        if colorChosen && features.contains(.rgb) { sendColor() }
        if let c = chargeLimit, features.contains(.chargeLimit) { attempt { try client.setCharge(c) } }
        if let on = fnLock, features.contains(.fnLock) { attempt { try client.setFnLock(on) } }
        if let on = optimalBrightness, features.contains(.optimalBrightness) { attempt { try client.setOptimalBrightness(on) } }
        applied = true
        refresh()
    }

    /// The USB keyboard's saved settings, when the firmware doesn't handle them.
    private func applyAura() {
        guard auraAvailable else { return }
        aura.forgetGreeting()
        if let l = kbdLevel, !features.contains(.kbdBacklight) { aura.setBrightness(l) }
        if colorChosen, !features.contains(.rgb) { sendColor() }
    }

    func setPolicy(_ p: Policy) {
        attempt { try client.setThermal(p.rawValue) }
        if lastError == nil { policy = p }
        refresh()
    }

    func setKbd(_ level: Int) {
        if auraAvailable { aura.setBrightness(level) }
        if features.contains(.kbdBacklight) {
            attempt { try client.setKbd(level) }
            if lastError == nil { kbdLevel = level }
            refresh()
        } else {
            kbdLevel = level
        }
    }

    func sendColor() {
        let (r, g, b) = color.rgb255
        guard features.contains(.rgb) else {
            aura.setLight(mode: effect.rawValue, r: r, g: g, b: b, speed: speed)
            colorChosen = true
            return
        }
        attempt {
            try client.setRGB(mode: effect.rawValue, r: r, g: g, b: b, speed: speed, save: false)
        }
        if lastError == nil { colorChosen = true }
    }

    /// Store the current colour in the firmware too, so it survives a reboot into Windows.
    func saveColorToFirmware() {
        let (r, g, b) = color.rgb255
        attempt {
            try client.setRGB(mode: effect.rawValue, r: r, g: g, b: b, speed: speed, save: true)
        }
    }

    func setLightsWhenAsleep(_ on: Bool) {
        attempt { try client.setRGBState(boot: true, awake: true, sleep: on, keyboard: true, save: true) }
        if lastError == nil { lightsWhenAsleep = on }
    }

    func setCharge(_ percent: Int) {
        attempt { try client.setCharge(percent) }
        if lastError == nil { chargeLimit = percent }
        refresh()
    }

    func setPanelOD(_ on: Bool) {
        attempt { try client.setPanelOD(on) }
        refresh()
    }

    /// The firmware takes seconds to power the dGPU down or up: keep it off the main
    /// thread so the confirmation closes at once and the panel stays usable.
    func setEco(_ on: Bool) {
        ecoBusy = true
        let client = self.client
        DispatchQueue.global(qos: .userInitiated).async {
            var message: String?
            do { try client.setDGPUDisabled(on) } catch { message = "\(error)" }
            Task { @MainActor in
                self.ecoBusy = false
                self.lastError = message
                self.refresh()
            }
        }
    }

    func setFnLock(_ on: Bool) {
        attempt { try client.setFnLock(on) }
        if lastError == nil { fnLock = on }
        refresh()
    }

    func setOptimalBrightness(_ on: Bool) {
        attempt { try client.setOptimalBrightness(on) }
        if lastError == nil { optimalBrightness = on }
        refresh()
    }

    func setBootSound(_ on: Bool) {
        attempt { try client.setBootSound(on) }
        refresh()
    }

    // MARK: - Fan curves: the kext keeps them until it unloads, the app across reboots

    private func curveKey(fan: Int, policy: Policy) -> String { "curve.\(fan).\(policy.rawValue)" }

    private func savedCurve(fan: Int, policy: Policy) -> FanCurve? {
        guard let d = defaults.dictionary(forKey: curveKey(fan: fan, policy: policy)),
              let temps = d["temps"] as? [Int], let percents = d["percents"] as? [Int],
              temps.count == Int(ASUS_FAN_CURVE_POINTS), percents.count == temps.count else { return nil }
        return FanCurve(fan: fan, policy: policy.rawValue, enabled: true, temps: temps, percents: percents)
    }

    func fanCurve(fan: Int, policy: Policy) -> FanCurve? {
        var curve: FanCurve?
        attempt { curve = try client.fanCurve(fan: fan, policy: policy.rawValue) }
        return curve
    }

    func applyFanCurve(_ curve: FanCurve) {
        var c = curve
        c.enabled = true
        attempt { try client.setFanCurve(c) }
        guard lastError == nil, let p = Policy(rawValue: c.policy) else { return }
        defaults.set(["temps": c.temps, "percents": c.percents], forKey: curveKey(fan: c.fan, policy: p))
    }

    func clearFanCurve(fan: Int, policy: Policy) {
        guard var c = fanCurve(fan: fan, policy: policy) else { return }
        c.enabled = false
        attempt { try client.setFanCurve(c) }
        if lastError == nil { defaults.removeObject(forKey: curveKey(fan: fan, policy: policy)) }
    }

    // MARK: - Fans: poll only while the menu is open

    func startPolling() {
        refresh()
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }
}

// MARK: - Colour helpers

extension Color {
    init?(hex: String) {
        guard hex.count == 6, let v = UInt32(hex, radix: 16) else { return nil }
        self.init(red: Double((v >> 16) & 0xff) / 255,
                  green: Double((v >> 8) & 0xff) / 255,
                  blue: Double(v & 0xff) / 255)
    }

    var rgb255: (Int, Int, Int) {
        let ns = NSColor(self).usingColorSpace(.sRGB) ?? .white
        func c(_ x: CGFloat) -> Int { Int((min(max(x, 0), 1) * 255).rounded()) }
        return (c(ns.redComponent), c(ns.greenComponent), c(ns.blueComponent))
    }

    var hex: String {
        let (r, g, b) = rgb255
        return String(format: "%02x%02x%02x", r, g, b)
    }
}
