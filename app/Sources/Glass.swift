// SPDX-License-Identifier: GPL-2.0
// Liquid Glass on macOS 26; the plain look before it. Pickers, toggles and text
// fields adopt it by themselves when built with the macOS 26 SDK. The compiler
// check keeps this building on toolchains older than that SDK (Swift 6.2).
import SwiftUI

extension View {
    /// The menu-bar panel: its whole window becomes see-through glass, controls on top.
    @ViewBuilder func glassWindow() -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            self.background(PanelGlass().ignoresSafeArea())
                .containerBackground(.clear, for: .window)
        } else {
            self
        }
        #else
        self
        #endif
    }

    /// Every button inside this view, unless it sets a style of its own.
    @ViewBuilder func glassButtons() -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            self.buttonStyle(.glass)
        } else {
            self
        }
        #else
        self
        #endif
    }

    /// The button that matters most in its group.
    @ViewBuilder func glassProminentButton() -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            self.buttonStyle(.glassProminent)
        } else {
            self
        }
        #else
        self
        #endif
    }

    /// A button in a row where one is chosen (performance mode, DPI slot).
    @ViewBuilder func glassChoiceButton(selected: Bool) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            if selected { self.buttonStyle(.glassProminent) } else { self.buttonStyle(.glass) }
        } else {
            plainChoiceButton(selected: selected)
        }
        #else
        plainChoiceButton(selected: selected)
        #endif
    }

    private func plainChoiceButton(selected: Bool) -> some View {
        buttonStyle(.bordered)
            .tint(selected ? .accentColor : nil)
            .background(selected ? Color.accentColor.opacity(0.2) : .clear, in: RoundedRectangle(cornerRadius: 6))
    }

    /// A small round button with only an icon.
    @ViewBuilder func glassIconButton() -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            self.buttonStyle(.glass).buttonBorderShape(.circle)
        } else {
            self.buttonStyle(.borderless)
        }
        #else
        self.buttonStyle(.borderless)
        #endif
    }
}

#if compiler(>=6.2)
/// AppKit's glass, because it refracts what is behind the window; SwiftUI's
/// .glassEffect only has the window's own content to work with. The window has
/// to stop drawing a background of its own for that to show.
@available(macOS 26.0, *)
private struct PanelGlass: NSViewRepresentable {
    final class GlassView: NSGlassEffectView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            window.isOpaque = false
            window.backgroundColor = .clear
            hideEffectViews(in: window.contentView?.superview)
        }

        private func hideEffectViews(in view: NSView?) {
            guard let view, view !== self else { return }
            if view is NSVisualEffectView { view.isHidden = true }
            view.subviews.forEach(hideEffectViews)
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
