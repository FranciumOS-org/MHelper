// SPDX-License-Identifier: GPL-2.0
// MHelper: menu-bar app for MHelper.kext.
import SwiftUI

@main
struct MHelperApp: App {
    @NSApplicationDelegateAdaptor(StatusPanelController.self) private var panel

    // Everything is in the menu-bar panel (StatusPanel.swift); an App needs a scene.
    var body: some Scene {
        Settings { EmptyView() }
    }
}

struct PanelView: View {
    @EnvironmentObject var ctl: Controller
    @EnvironmentObject var mouse: MouseController
    @State private var tab = 0
    private let swatches: [Color] = [.white, .red, .orange, .yellow, .green, .cyan, .blue, .purple, .pink]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if mouse.model != nil {
                Picker("", selection: $tab) {
                    Label("Laptop", systemImage: "laptopcomputer").tag(0)
                    Label("Mouse", systemImage: "computermouse").tag(1)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            if mouse.model != nil && tab == 1 {
                MouseView()
            } else if ctl.status == nil {
                notLoaded
                if ctl.hasRGB || ctl.hasBrightness { keyboardSection }
            } else {
                if ctl.features.contains(.thermal) { modeSection }
                if !ctl.features.intersection([.cpuFan, .gpuFan, .midFan]).isEmpty { fanSection }
                if !ctl.features.intersection([.cpuFanCurve, .gpuFanCurve, .midFanCurve]).isEmpty { FanCurveSection() }
                if ctl.hasBrightness || ctl.hasRGB { keyboardSection }
                if ctl.features.contains(.chargeLimit) { batterySection }
                if ctl.features.contains(.panelOD) || ctl.features.contains(.dgpu) || ctl.features.contains(.optimalBrightness) { displaySection }
                if ctl.features.contains(.fnLock) || ctl.features.contains(.bootSound) { systemSection }
            }
            if let err = ctl.lastError, ctl.status != nil, !(mouse.model != nil && tab == 1) {
                Label(err, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                Toggle("Open at login", isOn: $ctl.launchAtLogin)
                    .toggleStyle(.checkbox)
                    .font(.caption)
                Toggle("Solid panels (no Liquid Glass)", isOn: $ctl.solidPanels)
                    .toggleStyle(.checkbox)
                    .font(.caption)
                HStack {
                    Spacer()
                    Button("Quit") { NSApp.terminate(nil) }
                        .controlSize(.small)
                }
            }
        }
        .padding(14)
        .frame(width: 300)
        .glassButtons()
    }

    private func confirmEco() {
        let alert = NSAlert()
        alert.messageText = "Turn off the NVIDIA GPU?"
        alert.informativeText = "The dGPU stays powered off, in Windows too, until you turn Eco mode off again. A reboot may be needed for it to come back."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Turn off").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        alert.window.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn { ctl.setEco(true) }
    }

    private var notLoaded: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Driver not loaded", systemImage: "bolt.slash")
                .font(.headline)
            Text(ctl.lastError ?? "MHelper.kext is not running.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("Put MHelper.kext in EFI/OC/Kexts, add it to config.plist and reboot. See \"How to install.txt\".")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Retry") { ctl.refresh(); ctl.applySaved() }
                .controlSize(.small)
        }
    }

    private func header(_ title: String) -> some View {
        Text(title).font(.caption).foregroundStyle(.secondary).textCase(.uppercase)
    }

    private var modeSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            header("Performance")
            GlassRow {
                ForEach(Policy.uiOrder) { p in
                    Button {
                        ctl.setPolicy(p)
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: p.symbol)
                            Text(p.title).font(.caption)
                        }
                        .frame(maxWidth: .infinity, minHeight: 40)
                    }
                    .glassChoiceButton(selected: ctl.policy == p)
                }
            }
        }
    }

    private var fanSection: some View {
        HStack {
            if ctl.features.contains(.cpuFan) {
                fanTile("CPU fan", ctl.status?.cpuFanRPM)
            }
            if ctl.features.contains(.gpuFan) {
                fanTile("GPU fan", ctl.status?.gpuFanRPM)
            }
            if ctl.features.contains(.midFan) {
                fanTile("Mid fan", ctl.status?.midFanRPM)
            }
        }
    }

    private func fanTile(_ title: String, _ rpm: UInt32?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(rpm.map { "\($0) rpm" } ?? "–")
                .font(.system(.body, design: .rounded).monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var keyboardSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            header("Keyboard")
            if ctl.hasBrightness {
                Picker("Brightness", selection: Binding(
                    get: { ctl.kbdLevel ?? Int(ctl.status?.kbdLevel ?? 0) },
                    set: { ctl.setKbd($0) })) {
                    Text("Off").tag(0)
                    Text("Low").tag(1)
                    Text("Mid").tag(2)
                    Text("High").tag(3)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            if let error = ctl.auraError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            if ctl.hasRGB {
                GlassRow(spacing: 5) {
                    ForEach(swatches.indices, id: \.self) { i in
                        ColorSwatch(color: swatches[i]) {
                            ctl.color = swatches[i]
                            ctl.sendColor()
                        }
                    }
                    ColorPicker("", selection: Binding(
                        get: { ctl.color },
                        set: { ctl.color = $0; ctl.sendColor() }), supportsOpacity: false)
                        .labelsHidden()
                        .help("System colour picker")
                }
                HStack(alignment: .center, spacing: 12) {
                    ColorWheel(color: $ctl.color, onChange: { ctl.sendColor() })
                        .frame(width: 120, height: 120)
                    VStack(alignment: .leading, spacing: 8) {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(ctl.color)
                            .frame(width: 104, height: 36)
                            .overlay(RoundedRectangle(cornerRadius: 6)
                                .stroke(.secondary.opacity(0.4), lineWidth: 0.5))
                        HexField(color: $ctl.color, onChange: { ctl.sendColor() })
                        let (r, g, b) = ctl.color.rgb255
                        Text("R \(r)  G \(g)  B \(b)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                HStack {
                    Picker("Effect", selection: Binding(
                        get: { ctl.effect },
                        set: { ctl.effect = $0; ctl.sendColor() })) {
                        ForEach(Effect.allCases) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                    if ctl.effect != .staticColor {
                        Picker("Speed", selection: Binding(
                            get: { ctl.speed },
                            set: { ctl.speed = $0; ctl.sendColor() })) {
                            Text("Slow").tag(0)
                            Text("Medium").tag(1)
                            Text("Fast").tag(2)
                        }
                        .labelsHidden()
                    }
                }
                HStack {
                    if ctl.features.contains(.rgbState) {
                        Toggle("Lit while asleep", isOn: Binding(
                            get: { ctl.lightsWhenAsleep },
                            set: { ctl.setLightsWhenAsleep($0) }))
                            .toggleStyle(.checkbox)
                            .font(.caption)
                    }
                    Spacer()
                    if ctl.canSaveColor {
                        Button("Save to firmware") { ctl.saveColorToFirmware() }
                            .controlSize(.small)
                            .help("Keep this colour after reboot, also in Windows")
                    }
                }
            }
        }
    }

    private var batterySection: some View {
        VStack(alignment: .leading, spacing: 6) {
            header("Battery")
            Picker("Charge limit", selection: Binding(
                get: { ctl.chargeLimit ?? 100 },
                set: { ctl.setCharge($0) })) {
                Text("60%").tag(60)
                Text("80%").tag(80)
                Text("100%").tag(100)
            }
            .pickerStyle(.segmented)
        }
    }

    private var systemSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            header("System")
            if ctl.features.contains(.fnLock) {
                Toggle("Fn lock", isOn: Binding(
                    get: { ctl.status?.fnLock ?? ctl.fnLock ?? true },
                    set: { ctl.setFnLock($0) }))
            }
            if ctl.features.contains(.bootSound) {
                Toggle("Boot sound", isOn: Binding(
                    get: { ctl.status?.bootSound ?? false },
                    set: { ctl.setBootSound($0) }))
            }
        }
    }

    private var displaySection: some View {
        VStack(alignment: .leading, spacing: 6) {
            header("Display & GPU")
            if ctl.features.contains(.optimalBrightness) {
                Toggle("Optimal display brightness", isOn: Binding(
                    get: { ctl.status?.optimalBrightness ?? ctl.optimalBrightness ?? false },
                    set: { ctl.setOptimalBrightness($0) }))
                    .help("ASUS changes the backlight with the picture. Off keeps it steady. MHelper re-applies your choice at launch.")
            }
            if ctl.features.contains(.panelOD) {
                Toggle("Panel overdrive", isOn: Binding(
                    get: { ctl.status?.panelOD ?? false },
                    set: { ctl.setPanelOD($0) }))
            }
            if ctl.features.contains(.dgpu) {
                Toggle("Eco mode (NVIDIA GPU off)", isOn: Binding(
                    get: { ctl.status?.dgpuDisabled ?? false },
                    set: { on in if on { confirmEco() } else { ctl.setEco(false) } }))
                    .disabled(ctl.status?.gpuMuxHybrid == false || ctl.ecoBusy)
                if ctl.status?.gpuMuxHybrid == false {
                    Text("The GPU MUX is in dGPU-only mode; switch it back in Windows first.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}
