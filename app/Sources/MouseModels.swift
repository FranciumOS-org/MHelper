// SPDX-License-Identifier: GPL-2.0
// ROG / TUF mice: one entry per model, from G-Helper's
// app/Peripherals/Mouse/Models/*.cs (seerge/g-helper, fetched 2026-10-09),
// with each class's inherited overrides flattened. Only what the Mouse tab uses:
// DPI, polling rate, angle snapping, lighting, battery, power-off, lift-off,
// debounce, buttons. Balteus (mouse pad) and Bulwark Dock are left out: they
// aren't mice and need their own packets.
import Foundation

enum MouseZone: UInt8 {
    case logo = 0, wheel = 1, underglow = 2
    var title: String {
        switch self {
        case .logo: return "Logo"
        case .wheel: return "Scroll wheel"
        case .underglow: return "Underglow"
        }
    }
}

/// Packet differences between mouse families (G-Helper overrides).
struct MouseQuirks: OptionSet {
    let rawValue: Int
    /// Polling read at byte 9, write 51 31 02; angle snapping read at 13, write 51 31 04;
    /// debounce read at 11, write 51 31 03 (Gladius II, Strix Carry, Strix Impact, TUF M5).
    static let legacySensor  = MouseQuirks(rawValue: 1 << 0)
    /// Only the polling *read* is at byte 9 (Pugio).
    static let pollingReadAt9 = MouseQuirks(rawValue: 1 << 1)
    /// All zones come in one 12 03 00 answer, 5 bytes per zone at 5 + zone*5.
    static let lightingAllInOne = MouseQuirks(rawValue: 1 << 2)
    /// Gladius II PNK: one answer, 9 bytes per zone after an empty block; write has a dual-colour byte.
    static let lightingPink  = MouseQuirks(rawValue: 1 << 3)
    /// Rainbow sends red and speed 0x64 (Gladius II, Pugio).
    static let rainbowGladius = MouseQuirks(rawValue: 1 << 4)
    /// Strix Impact: 51 28 00 00 mode brightness r g b, no zone.
    static let lightingImpact1 = MouseQuirks(rawValue: 1 << 5)
    /// React is mode 3 on the wire (Chakram Core, Impact II, TUF M3/M5).
    static let reactIs3      = MouseQuirks(rawValue: 1 << 6)
    /// Off is 0xFF on the wire instead of 0xF0 (Keris Wireless, Impact II Wireless).
    static let offIsFF       = MouseQuirks(rawValue: 1 << 7)
    /// TUF M3 Gen II: DPI slot is 0-based on the wire.
    static let slotZeroBased = MouseQuirks(rawValue: 1 << 8)
    /// Active DPI slot is at byte 11 of 12 00 (Strix Carry), not 12.
    static let slotAt11      = MouseQuirks(rawValue: 1 << 9)
}

/// Settings a model has, and how its packets for them differ (G-Helper Has*() and overrides).
struct MouseFeatures: OptionSet {
    let rawValue: Int
    static let battery      = MouseFeatures(rawValue: 1 << 0)
    static let autoPowerOff = MouseFeatures(rawValue: 1 << 1)
    static let liftOff      = MouseFeatures(rawValue: 1 << 2)
    static let debounce     = MouseFeatures(rawValue: 1 << 3)
    /// Battery comes in steps of 25 %.
    static let batterySteps = MouseFeatures(rawValue: 1 << 4)
    /// Lift-off read at byte 5, write 51 35 00 00 value.
    static let liftOffShort = MouseFeatures(rawValue: 1 << 5)
    /// Strix Carry: battery at byte 7, power-off at 5, no low-battery warning.
    static let energyCarry  = MouseFeatures(rawValue: 1 << 6)
}

/// One remappable button. `group` and `position` say where 12 05 reports it;
/// a nil group means the mouse can't report it, so the app remembers what it wrote.
struct MouseButton {
    var source: UInt16
    var name: String
    var group: UInt8? = 0
    var position = 0

    private static func group0(_ names: [(UInt16, String)]) -> [MouseButton] {
        names.enumerated().map { MouseButton(source: $1.0, name: $1.1, position: $0) }
    }
    private static let standardNames: [(UInt16, String)] = [
        (0x01F0, "Left click"), (0x01F1, "Right click"), (0x01F2, "Scroll click"), (0x01E4, "Side back"),
        (0x01E5, "Side forward"), (0x01E6, "DPI button"), (0x01E8, "Scroll up"), (0x01E9, "Scroll down"),
    ]
    private static func joystick(from first: UInt16 = 0x01D0) -> [MouseButton] {
        [("Joystick up", 0), ("Joystick down", 1), ("Joystick forward", 2), ("Joystick back", 3)].map {
            MouseButton(source: first + $0.1, name: $0.0, group: nil)
        }
    }
    static let standard = group0(standardNames)
    static let chakram = standard + joystick()
    static let chakramX: [MouseButton] = [
        MouseButton(source: 0x01F0, name: "Left click", position: 0),
        MouseButton(source: 0x01F1, name: "Right click", position: 1),
        MouseButton(source: 0x01F2, name: "Scroll click", position: 2),
        MouseButton(source: 0x01E6, name: "DPI button", position: 5),
        MouseButton(source: 0x01E8, name: "Scroll up", position: 6),
        MouseButton(source: 0x01E9, name: "Scroll down", position: 7),
    ] + joystick() + [
        MouseButton(source: 0x01EA, name: "Side button A", group: 1, position: 2),
        MouseButton(source: 0x01EB, name: "Side button B", group: 1, position: 3),
        MouseButton(source: 0x01EC, name: "Side button C", group: 1, position: 4),
        MouseButton(source: 0x01ED, name: "Side button D", group: 1, position: 5),
    ]
    static let spathaX = standard + (0..<6).map {
        MouseButton(source: 0x01EA + UInt16($0), name: "Side button \($0 + 1)", group: 1, position: $0)
    }
}

/// What a button can do (G-Helper's binding lists). Rapid fire isn't here: it needs
/// a rate setting of its own. HID key codes; on a Mac "Win" is Command, "Alt" Option.
enum MouseBinding {
    static let groups: [(title: String, items: [(code: UInt16, name: String)])] = [
        ("Mouse", [(0x01F0, "Left click"), (0x01F1, "Right click"), (0x01F2, "Middle click"),
                   (0x01E3, "Double click"), (0x01E4, "Back"), (0x01E5, "Forward"), (0x01E6, "DPI switch"),
                   (0x01E7, "Target focus"), (0x01E8, "Scroll up"), (0x01E9, "Scroll down"), (0x0000, "Disabled")]),
        ("Media", [(0x00F6, "Volume up"), (0x00F5, "Volume down"), (0x00F2, "Next track"),
                   (0x00F3, "Previous track"), (0x00F4, "Mute"), (0x00F0, "Play/Pause"), (0x00F1, "Stop")]),
        ("Keyboard", keys),
    ]
    private static let keys: [(code: UInt16, name: String)] = {
        var k = [(code: UInt16, name: String)]()
        for (i, c) in "ABCDEFGHIJKLMNOPQRSTUVWXYZ".enumerated() { k.append((0x04 + UInt16(i), String(c))) }
        for (i, c) in "1234567890".enumerated() { k.append((0x1E + UInt16(i), String(c))) }
        k += [(0x28, "Return"), (0x29, "Escape"), (0x2A, "Delete (backspace)"), (0x2B, "Tab"), (0x2C, "Space"),
              (0x2D, "-"), (0x2E, "="), (0x2F, "["), (0x30, "]"), (0x33, ";"), (0x34, "'"), (0x36, ","),
              (0x37, "."), (0x38, "/")]
        for i in 0..<12 { k.append((0x3A + UInt16(i), "F\(i + 1)")) }
        for i in 0..<12 { k.append((0x68 + UInt16(i), "F\(i + 13)")) }
        k += [(0x49, "Insert"), (0x4A, "Home"), (0x4B, "Page up"), (0x4C, "Forward delete"), (0x4D, "End"),
              (0x4E, "Page down"), (0x4F, "Right"), (0x50, "Left"), (0x51, "Down"), (0x52, "Up")]
        for i in 0..<9 { k.append((0x59 + UInt16(i), "Num \(i + 1)")) }
        k += [(0x62, "Num 0"), (0x63, "Num ."), (0xE0, "Left Control"), (0xE1, "Left Shift"), (0xE2, "Left Option"),
              (0xE3, "Left Command"), (0xE4, "Right Control"), (0xE5, "Right Shift"), (0xE6, "Right Option"),
              (0xE7, "Right Command")]
        return k
    }()

    static func name(_ code: UInt16) -> String {
        for g in groups { if let i = g.items.first(where: { $0.code == code }) { return i.name } }
        return String(format: "Other (0x%04X)", code)
    }
    static func isKnown(_ code: UInt16) -> Bool { groups.contains { $0.items.contains { $0.code == code } } }
}

struct MouseModel {
    var pid: Int
    /// For mice behind the Omni receiver (0x1ACE): the PIDs the receiver reports for this mouse.
    var omniPids: [Int] = []
    var name: String
    var reportId: UInt8 = 0
    var dpiSlots = 4
    var minDPI = 100
    var maxDPI: Int
    var dpiStep = 50
    var xyDPI = false
    var dpiColors = false
    var canChangeSlot = true
    var pollingRates: [Int] = [125, 250, 500, 1000]
    var angleSnapping = true
    var zones: [MouseZone] = []
    var modes: [MouseLightMode] = MouseLightMode.allCases
    var maxBrightness = 100
    var quirks: MouseQuirks = []
    var features: MouseFeatures = []
    var buttons = MouseButton.standard

    var hasRGB: Bool { !zones.isEmpty }
    var isOmni: Bool { !omniPids.isEmpty }

    static let vendorID = 0x0B05
    static let omniPID = 0x1ACE

    // Shorthands for the mode lists G-Helper's models allow
    private static let sbcr: [MouseLightMode] = [.staticColor, .breathe, .cycle, .react]
    private static let sbcrb: [MouseLightMode] = [.staticColor, .breathe, .cycle, .react, .battery]
    private static let sbcrbo: [MouseLightMode] = [.staticColor, .breathe, .cycle, .react, .battery, .off]
    private static let sbcRrc: [MouseLightMode] = [.staticColor, .breathe, .cycle, .rainbow, .react, .comet]
    private static let lsu: [MouseZone] = [.logo, .wheel, .underglow]
    private static let ls: [MouseZone] = [.logo, .wheel]
    private static let to8k = [125, 250, 500, 1000, 2000, 4000, 8000]

    static let all: [MouseModel] = {
        var m = [MouseModel]()
        func add(_ x: MouseModel) { m.append(x) }

        // ROG Chakram X (XY DPI, DPI colours)
        let chakramX = MouseModel(pid: 0x1A1A, name: "ROG Chakram X (Wireless)", maxDPI: 36_000, xyDPI: true,
                                  dpiColors: true, pollingRates: [250, 500, 1000], zones: lsu)
        add(chakramX)
        add(chakramX.with(pid: 0x1A18, name: "ROG Chakram X (Wired)") { $0.pollingRates = [250, 500, 1000, 2000, 4000, 8000] })

        // ROG Gladius III Aimpoint family
        let g3a = MouseModel(pid: 0x1A72, name: "ROG Gladius III Aimpoint (Wireless)", maxDPI: 36_000, xyDPI: true,
                             dpiColors: true, zones: lsu)
        add(g3a)
        add(g3a.with(pid: 0x1A70, name: "ROG Gladius III Aimpoint (Wired)"))
        let eva2 = g3a.with(pid: 0x1B0C, name: "ROG Gladius III Eva 2 (Wireless)") {
            $0.zones = [.logo]
            $0.modes = [.staticColor, .breathe, .cycle, .react, .comet, .battery]
        }
        add(eva2)
        add(eva2.with(pid: 0x1B0A, name: "ROG Gladius III Eva 2 (Wired)"))
        add(g3a.with(pid: omniPID, name: "ROG Gladius III Aimpoint (Omni)") { $0.omniPids = [0x1A72]; $0.reportId = 3 })

        // ROG Gladius III
        let g3 = MouseModel(pid: 0x197F, name: "ROG Gladius III (Wireless)", maxDPI: 26_000, zones: lsu)
        add(g3)
        add(g3.with(pid: 0x197D, name: "ROG Gladius III (Wired)"))
        add(g3.with(pid: 0x197B, name: "ROG Gladius III") { $0.modes = sbcRrc })

        // ROG Gladius II family (older protocol)
        let g2Legacy: MouseQuirks = [.legacySensor, .lightingAllInOne, .rainbowGladius]
        add(MouseModel(pid: 0x18A0, name: "ROG Gladius II Wireless", dpiSlots: 2, maxDPI: 16_000, dpiStep: 100,
                       zones: ls, modes: [.staticColor, .breathe, .cycle, .react, .battery], maxBrightness: 4,
                       quirks: g2Legacy))
        let g2o = MouseModel(pid: 0x1877, name: "ROG Gladius II Origin", dpiSlots: 2, maxDPI: 12_000, dpiStep: 100,
                             zones: lsu, modes: sbcRrc, maxBrightness: 4, quirks: g2Legacy)
        add(g2o)
        add(g2o.with(pid: 0x1845, name: "ROG Gladius II"))
        add(g2o.with(pid: 0x18B1, name: "ROG Gladius II Origin COD"))
        add(g2o.with(pid: 0x18CD, name: "ROG Gladius II PNK LTD") {
            $0.zones = [.wheel, .underglow]
            $0.quirks = [.legacySensor, .lightingPink]
        })

        // ROG Harpe Ace family
        let harpeAL = MouseModel(pid: 0x1A94, name: "ROG Harpe Ace Aim Lab Edition (Wireless)", minDPI: 50,
                                 maxDPI: 36_000, xyDPI: true, dpiColors: true, zones: [.wheel], modes: sbcrbo)
        add(harpeAL)
        add(harpeAL.with(pid: 0x1A92, name: "ROG Harpe Ace Aim Lab Edition (Wired)"))
        add(harpeAL.with(pid: omniPID, name: "ROG Harpe Ace Aim Lab Edition (Omni)") { $0.omniPids = [0x1A94]; $0.reportId = 3 })
        add(harpeAL.with(pid: 0x1B67, name: "ROG Harpe Ace Extreme (Wired)") { $0.maxDPI = 42_000 })
        add(harpeAL.with(pid: omniPID, name: "ROG Harpe Ace Extreme (Omni)") {
            $0.maxDPI = 42_000; $0.omniPids = [0x1B68, 0x1B69]; $0.reportId = 3
        })
        let harpeMini = MouseModel(pid: 0x1B63, name: "ROG Harpe Ace Mini (Wired)", maxDPI: 42_000, xyDPI: true,
                                   dpiColors: true, zones: [.wheel], modes: sbcrbo)
        add(harpeMini)
        add(harpeMini.with(pid: omniPID, name: "ROG Harpe Ace Mini (Omni)") { $0.omniPids = [0x1B65]; $0.reportId = 3 })
        let harpe2 = MouseModel(pid: 0x1C69, name: "ROG Harpe II Ace (Wired)", maxDPI: 42_000, xyDPI: true,
                                dpiColors: true, pollingRates: to8k, zones: [.wheel], modes: sbcrbo)
        add(harpe2)
        add(harpe2.with(pid: 0x1AD0, name: "ROG Harpe II Ace (Wireless)") { $0.reportId = 3 })

        // ROG Keris II
        let keris2Ace = MouseModel(pid: 0x1B16, name: "ROG Keris II Ace (Wired)", maxDPI: 42_000, xyDPI: true,
                                   dpiColors: true, zones: [.logo], modes: sbcrbo)
        add(keris2Ace)
        add(keris2Ace.with(pid: omniPID, name: "ROG Keris II Ace (Omni)") { $0.omniPids = [0x1B1A, 0x1B18]; $0.reportId = 3 })
        let keris2O = MouseModel(pid: 0x1C0C, name: "ROG Keris II Origin (Wired)", maxDPI: 42_000, xyDPI: true,
                                 dpiColors: true, zones: lsu, modes: sbcrbo)
        add(keris2O)
        add(keris2O.with(pid: omniPID, name: "ROG Keris II Origin (Omni)") { $0.omniPids = [0x1C0E]; $0.reportId = 3 })
        add(keris2O.with(pid: 0x1D4C, name: "ROG Keris II Origin KJP (Wired)"))
        add(keris2O.with(pid: omniPID, name: "ROG Keris II Origin KJP (Omni)") { $0.omniPids = [0x1D4E]; $0.reportId = 3 })

        // ROG Keris (Wireless)
        let keris = MouseModel(pid: 0x1960, name: "ROG Keris (Wireless)", maxDPI: 16_000, dpiStep: 100,
                               canChangeSlot: false, zones: ls, modes: sbcrbo, maxBrightness: 4, quirks: [.offIsFF])
        add(keris)
        add(keris.with(pid: 0x195C, name: "ROG Keris"))
        add(keris.with(pid: 0x195E, name: "ROG Keris (Wired)"))
        add(keris.with(pid: 0x1A59, name: "ROG Keris EVA Edition"))
        add(keris.with(pid: 0x1A57, name: "ROG Keris EVA Edition (Wired)"))

        // ROG Keris Wireless Aimpoint
        let kerisAP = MouseModel(pid: 0x1A68, name: "ROG Keris Wireless Aimpoint (Wireless)", maxDPI: 36_000,
                                 xyDPI: true, dpiColors: true, zones: [.logo], modes: sbcrb)
        add(kerisAP)
        add(kerisAP.with(pid: 0x1A66, name: "ROG Keris Wireless Aimpoint (Wired)"))
        add(kerisAP.with(pid: omniPID, name: "ROG Keris Wireless Aimpoint (Omni)") { $0.omniPids = [0x1A68, 0x1A6A]; $0.reportId = 3 })

        // ASUS MD200 (no lighting)
        add(MouseModel(pid: 0x1A24, name: "ASUS Mouse MD200", dpiSlots: 2, maxDPI: 4_200,
                       pollingRates: [125, 250], angleSnapping: false))

        // ROG Pugio
        add(MouseModel(pid: 0x1846, name: "ROG Pugio", dpiSlots: 2, minDPI: 50, maxDPI: 7_200, zones: lsu,
                       modes: sbcRrc, maxBrightness: 4, quirks: [.pollingReadAt9, .lightingAllInOne, .rainbowGladius]))
        let pugio2 = MouseModel(pid: 0x1908, name: "ROG Pugio II (Wireless)", maxDPI: 16_000, dpiStep: 100,
                                canChangeSlot: false, zones: lsu, maxBrightness: 4, quirks: [.lightingAllInOne])
        add(pugio2)
        add(pugio2.with(pid: 0x1906, name: "ROG Pugio II (Wired)"))

        // ROG Spatha X
        let spatha = MouseModel(pid: 0x1979, name: "ROG Spatha X (Wireless)", maxDPI: 19_000, dpiColors: true,
                                pollingRates: [250, 500, 1000], zones: lsu)
        add(spatha)
        add(spatha.with(pid: 0x1977, name: "ROG Spatha X (Wired)"))

        // ROG Strix Carry (no lighting)
        add(MouseModel(pid: 0x18B4, name: "ROG Strix Carry", dpiSlots: 2, minDPI: 50, maxDPI: 7_200,
                       canChangeSlot: false, quirks: [.legacySensor, .slotAt11]))

        // ROG Strix Evolve
        add(MouseModel(pid: 0x185B, name: "ROG Strix Evolve", dpiSlots: 2, minDPI: 50, maxDPI: 7_200, dpiStep: 100,
                       zones: [.logo], modes: sbcr, maxBrightness: 4))

        // ROG Strix Impact family
        add(MouseModel(pid: 0x1847, name: "ROG Strix Impact", dpiSlots: 2, maxDPI: 5_000, angleSnapping: false,
                       zones: [.logo], modes: sbcr, maxBrightness: 4,
                       quirks: [.legacySensor, .lightingAllInOne, .lightingImpact1]))
        let impact2 = MouseModel(pid: 0x18E1, name: "ROG Strix Impact II", maxDPI: 6_200, dpiStep: 100, zones: lsu,
                                 modes: sbcr, maxBrightness: 4, quirks: [.lightingAllInOne, .reactIs3])
        add(impact2)
        add(impact2.with(pid: 0x1956, name: "ROG Strix Impact II Electro Punk"))
        add(impact2.with(pid: 0x19D2, name: "ROG Strix Impact II Moonlight White"))
        let impact2W = MouseModel(pid: 0x1949, name: "ROG Strix Impact II (Wireless)", maxDPI: 16_000, dpiStep: 100,
                                  canChangeSlot: false, zones: ls, modes: sbcrbo, maxBrightness: 4,
                                  quirks: [.lightingAllInOne, .offIsFF])
        add(impact2W)
        add(impact2W.with(pid: 0x1947, name: "ROG Strix Impact II (Wired)"))
        add(MouseModel(pid: 0x1A88, name: "ROG Strix Impact III", maxDPI: 12_000, zones: ls,
                       modes: [.staticColor, .breathe, .cycle, .react, .off]))
        add(MouseModel(pid: omniPID, omniPids: [0x1AD7], name: "ROG Strix Impact III Wireless (Omni)", reportId: 3,
                       maxDPI: 36_000, xyDPI: true, dpiColors: true, zones: [.wheel], modes: sbcrbo))

        // ROG Chakram
        let chakram = MouseModel(pid: 0x18E5, name: "ROG Chakram (Wireless)", maxDPI: 16_000, dpiStep: 100,
                                 canChangeSlot: false, zones: lsu, maxBrightness: 4, quirks: [.lightingAllInOne])
        add(chakram)
        add(chakram.with(pid: 0x18E3, name: "ROG Chakram (Wired)"))
        add(MouseModel(pid: 0x1958, name: "ROG Chakram Core", maxDPI: 16_000, dpiStep: 100, canChangeSlot: false,
                       zones: ls, modes: sbcr, maxBrightness: 4, quirks: [.lightingAllInOne, .reactIs3]))

        // TUF Gaming
        let m3 = MouseModel(pid: 0x1910, name: "TUF Gaming M3", maxDPI: 7_000, dpiStep: 100, zones: [.logo],
                            modes: sbcr, maxBrightness: 4, quirks: [.reactIs3])
        add(m3)
        add(m3.with(pid: 0x1A9B, name: "TUF Gaming M3 (Gen II)") {
            $0.maxDPI = 8_000; $0.dpiStep = 50; $0.maxBrightness = 100; $0.dpiColors = true
            $0.quirks = [.reactIs3, .slotZeroBased]
        })
        add(MouseModel(pid: 0x1A03, name: "TUF Gaming M4 Air", maxDPI: 16_000, dpiStep: 100))
        let m4w = MouseModel(pid: 0x19F4, name: "TUF Gaming M4 (Wireless)", maxDPI: 12_000, dpiStep: 100)
        add(m4w)
        add(m4w.with(pid: 0x1A8D, name: "TX Gaming Mouse (Wireless)") { $0.dpiStep = 50 })
        let txMini = m4w.with(pid: 0x1AF5, name: "TX Gaming Mouse Mini (Wireless)") { $0.dpiStep = 50; $0.xyDPI = true }
        add(txMini)
        add(txMini.with(pid: 0x1AF3, name: "TX Gaming Mouse Mini (Wired)"))
        let miku = txMini.with(pid: 0x1C57, name: "TUF Gaming Mini Miku Edition (Wireless)") { $0.zones = [.logo] }
        add(miku)
        add(miku.with(pid: 0x1C56, name: "TUF Gaming Mini Miku Edition (Wired)"))
        add(MouseModel(pid: 0x1898, name: "TUF Gaming M5", dpiSlots: 2, maxDPI: 6_200, dpiStep: 100, zones: [.logo],
                       modes: sbcr, maxBrightness: 4, quirks: [.legacySensor, .reactIs3]))
        return m.map(applyingFeatures)
    }()

    /// A stable ID for this model: its PID, or the paired mouse's PID behind an Omni receiver.
    var key: Int { omniPids.first ?? pid }

    /// G-Helper's flattened Has*() per class, by `key`. A PID not listed has none of these.
    private static let featureTable: [(features: MouseFeatures, keys: [Int])] = {
        let bpld: MouseFeatures = [.battery, .autoPowerOff, .liftOff, .debounce]
        let bpl: MouseFeatures = [.battery, .autoPowerOff, .liftOff]
        let bpd: MouseFeatures = [.battery, .autoPowerOff, .debounce]
        return [
            (bpld, [0x1A1A, 0x1A18, 0x1A72, 0x1A70, 0x1B0C, 0x1B0A, 0x197F, 0x197D, 0x1A94, 0x1A92, 0x1B67, 0x1B68,
                    0x1A68, 0x1A66]),
            (bpld.union(.batterySteps), [0x18E5, 0x18E3, 0x1908, 0x1906]),
            (bpld.union([.batterySteps, .liftOffShort]), [0x1960, 0x195E, 0x1A59, 0x1A57, 0x1949, 0x1947]),
            (bpld.union(.energyCarry), [0x18B4]),
            (bpl, [0x1B63, 0x1B65, 0x1C69, 0x1AD0, 0x1B16, 0x1B1A, 0x1C0C, 0x1C0E, 0x1D4C, 0x1D4E, 0x1979, 0x1977,
                   0x1AD7]),
            (bpd, [0x19F4, 0x1A8D, 0x1AF5, 0x1AF3, 0x1C57, 0x1C56]),
            (bpd.union(.batterySteps), [0x18A0]),
            ([.battery, .debounce], [0x1A24]),
            ([.liftOff, .debounce], [0x1877, 0x1845, 0x18B1, 0x18CD, 0x197B, 0x185B]),
            ([.liftOff, .debounce, .liftOffShort], [0x195C]),
            ([.liftOff], [0x1846, 0x1A03]),
            ([.liftOff, .liftOffShort], [0x1958]),
            ([.debounce], [0x1847, 0x18E1, 0x1956, 0x19D2, 0x1910, 0x1A9B, 0x1898]),
        ]
    }()

    private static func applyingFeatures(_ model: MouseModel) -> MouseModel {
        var m = model
        m.features = featureTable.first { $0.keys.contains(m.key) }?.features ?? []
        switch m.key {
        case 0x18E5, 0x18E3: m.buttons = MouseButton.chakram
        case 0x1A1A, 0x1A18: m.buttons = MouseButton.chakramX
        case 0x1979, 0x1977: m.buttons = MouseButton.spathaX
        default: break
        }
        return m
    }

    /// A copy with a different PID and name (and optional changes), like a G-Helper subclass.
    func with(pid: Int, name: String, _ change: (inout MouseModel) -> Void = { _ in }) -> MouseModel {
        var c = self
        c.pid = pid
        c.name = name
        change(&c)
        return c
    }

    /// Direct (non-Omni) models by USB product ID.
    static func direct(pid: Int) -> MouseModel? { all.first { $0.pid == pid && !$0.isOmni } }
    /// Omni models by the PID the receiver reports for the paired mouse.
    static func omni(pairedPid: Int) -> MouseModel? { all.first { $0.omniPids.contains(pairedPid) } }
}

enum MouseLightMode: UInt8, CaseIterable, Identifiable {
    // G-Helper's LightingMode values; per-model remapping happens in RogMouse.
    case staticColor = 0x00, breathe = 0x01, cycle = 0x02, rainbow = 0x03, react = 0x04, comet = 0x05,
         battery = 0x06, off = 0xF0
    var id: UInt8 { rawValue }
    var title: String {
        switch self {
        case .staticColor: return "Static"
        case .breathe: return "Breathing"
        case .cycle: return "Color cycle"
        case .rainbow: return "Rainbow"
        case .react: return "React"
        case .comet: return "Comet"
        case .battery: return "Battery level"
        case .off: return "Off"
        }
    }
    var usesColor: Bool { self == .staticColor || self == .breathe || self == .react || self == .comet }
}
