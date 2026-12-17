// SPDX-License-Identifier: GPL-2.0
// Liquid Glass on macOS 26; the plain look before it. Pickers, toggles and text
// fields adopt it by themselves when built with the macOS 26 SDK. The compiler
// check keeps this building on toolchains older than that SDK (Swift 6.2).
import SwiftUI

/// "Solid panels" in the app: plain backgrounds and buttons, no Liquid Glass.
/// Set from Controller.solidPanels before any panel is built.
enum GlassSetting {
    static var solid = false
}

extension View {
    /// The menu-bar panel's background, with the controls on top.
    @ViewBuilder func glassWindow() -> some View {
        if GlassSetting.solid {
            self.background(Color(nsColor: .windowBackgroundColor))
        } else {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            // The glass is so thin that text needs help over bright things behind it.
            self.shadow(color: .black.opacity(0.4), radius: 1.5)
                .background(PanelGlass())
        } else {
            self.background(PanelMaterial())
        }
        #else
        self.background(PanelMaterial())
        #endif
        }
    }

    /// Every button inside this view, unless it sets a style of its own.
    @ViewBuilder func glassButtons() -> some View {
        if GlassSetting.solid {
            self.buttonStyle(.bordered)
        } else {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            self.buttonStyle(PressGlassStyle())
        } else {
            self
        }
        #else
        self
        #endif
        }
    }

    /// The button that matters most in its group.
    @ViewBuilder func glassProminentButton() -> some View {
        if GlassSetting.solid {
            self.buttonStyle(.borderedProminent)
        } else {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            self.buttonStyle(PressGlassStyle(prominent: true))
        } else {
            self
        }
        #else
        self
        #endif
        }
    }

    /// A button in a row where one is chosen (performance mode, DPI slot).
    @ViewBuilder func glassChoiceButton(selected: Bool) -> some View {
        if GlassSetting.solid {
            plainChoiceButton(selected: selected)
        } else {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            self.buttonStyle(PressGlassStyle(prominent: selected))
        } else {
            plainChoiceButton(selected: selected)
        }
        #else
        plainChoiceButton(selected: selected)
        #endif
        }
    }

    private func plainChoiceButton(selected: Bool) -> some View {
        buttonStyle(.bordered)
            .tint(selected ? .accentColor : nil)
            .background(selected ? Color.accentColor.opacity(0.2) : .clear, in: RoundedRectangle(cornerRadius: 6))
    }

    /// A small round button with only an icon.
    @ViewBuilder func glassIconButton() -> some View {
        if GlassSetting.solid {
            self.buttonStyle(.borderless)
        } else {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            self.buttonStyle(PressGlassStyle(shape: AnyShape(.circle)))
        } else {
            self.buttonStyle(.borderless)
        }
        #else
        self.buttonStyle(.borderless)
        #endif
        }
    }
}

#if compiler(>=6.2)
/// Glass that turns clear and swells while the mouse holds it, as a slider's knob
/// does. Apple's own glass button only lightens a little when pressed.
@available(macOS 26.0, *)
private struct PressGlassStyle: ButtonStyle {
    var prominent = false
    var shape = AnyShape(.rect(cornerRadius: 8))

    @Environment(\.controlSize) private var controlSize
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let small = controlSize == .small || controlSize == .mini
        return configuration.label
            .padding(.horizontal, small ? 8 : 10)
            .padding(.vertical, small ? 3 : 4)
            .foregroundStyle(prominent ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .contentShape(shape)
            .glassEffect(glass(pressed: configuration.isPressed), in: shape)
            .scaleEffect(configuration.isPressed ? 1.06 : 1)
            .animation(.spring(duration: 0.25), value: configuration.isPressed)
            .opacity(isEnabled ? 1 : 0.5)
    }

    private func glass(pressed: Bool) -> Glass {
        switch (prominent, pressed) {
        case (false, false): .regular
        case (false, true): .clear
        case (true, false): .regular.tint(.accentColor)
        case (true, true): .clear.tint(.accentColor.opacity(0.35))
        }
    }
}

/// AppKit's Clear glass, like a desktop widget's. It shows what is behind the
/// window, which SwiftUI's .glassEffect can't.
///
/// The glass filter can bend the light at its edges, but AppKit leaves that nearly
/// off and offers no setting for it, so the filter's inputs are set directly. These
/// names are Apple's private ones: each is checked first, and on a macOS without
/// them the panel is simply plain glass.
@available(macOS 26.0, *)
private struct PanelGlass: NSViewRepresentable {
    private static let inputs: [String: Double] = [
        "inputRefractionOpacity": 1,
        // Strong but narrow: the bending stays in a thin band at the edges.
        "inputInnerRefractionAmount": -200,
        "inputInnerRefractionHeight": 16,
        "inputBlurRadius": 5,
        "inputFaceOpacity": 0.4,
    ]

    final class GlassView: NSGlassEffectView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            tune()
        }

        override func layout() {
            super.layout()
            tune()
        }

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            tune()
        }

        /// SwiftUI moves the glass into a shared layer higher up, so this starts at the
        /// window. Only the full-size glass: the buttons have some of their own.
        private func tune() {
            guard let window, let root = window.contentView?.superview?.layer else { return }
            tune(root, windowSize: window.frame.size)
            // The layer may not exist yet during layout.
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window, let root = window.contentView?.superview?.layer else { return }
                self.tune(root, windowSize: window.frame.size)
            }
        }

        private func tune(_ layer: CALayer, windowSize: CGSize) {
            let filters = (layer.filters as? [NSObject]) ?? []
            if layer.bounds.width >= windowSize.width - 2, layer.bounds.height >= windowSize.height - 2,
               let filter = filters.first(where: { $0.value(forKey: "name") as? String == "glassBackground" }) {
                let known = filter.perform(Selector(("inputKeys")))?.takeUnretainedValue() as? [String] ?? []
                for (key, value) in PanelGlass.inputs where known.contains(key) {
                    let path = "filters.glassBackground.\(key)"
                    if layer.value(forKeyPath: path) as? Double != value { layer.setValue(value, forKeyPath: path) }
                }
            }
            layer.sublayers?.forEach { tune($0, windowSize: windowSize) }
        }
    }

    func makeNSView(context: Context) -> GlassView {
        let view = GlassView()
        view.style = .clear
        view.cornerRadius = 16
        return view
    }

    func updateNSView(_ view: GlassView, context: Context) {}
}
#endif

/// The panel's background before macOS 26.
private struct PanelMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        view.wantsLayer = true
        view.layer?.cornerRadius = 12
        view.layer?.masksToBounds = true
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// Glass shapes close together in here blend, as a row of glass should.
struct GlassRow<Content: View>: View {
    var spacing: CGFloat = 6
    @ViewBuilder var content: () -> Content

    var body: some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { row }
        } else {
            row
        }
        #else
        row
        #endif
    }

    private var row: some View {
        HStack(spacing: spacing, content: content)
    }
}

/// One colour to tap. The colour stays exact: the glass is only the ring around it.
struct ColorSwatch: View {
    let color: Color
    let action: () -> Void

    var body: some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            Circle()
                .fill(color)
                .padding(2)
                .frame(width: 18, height: 18)
                .glassEffect(.regular.interactive(), in: .circle)
                .onTapGesture(perform: action)
        } else {
            plain
        }
        #else
        plain
        #endif
    }

    private var plain: some View {
        Circle()
            .fill(color)
            .frame(width: 18, height: 18)
            .overlay(Circle().stroke(.secondary.opacity(0.5), lineWidth: 0.5))
            .onTapGesture(perform: action)
    }
}
