// SPDX-License-Identifier: GPL-2.0
// The menu-bar icon and its panel. Not MenuBarExtra: on macOS 26 that puts a dark
// glass of its own behind the content, and nothing can make it thinner.
import Combine
import SwiftUI

private final class MenuPanel: NSPanel {
    var onCancel: (() -> Void)?
    // Borderless panels refuse key status by default; the hex and DPI fields need it.
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

@MainActor
final class StatusPanelController: NSObject, NSApplicationDelegate {
    private var ctl: Controller!
    private var mouse: MouseController!
    private var item: NSStatusItem!
    private var panel: MenuPanel!
    private var outsideClicks: Any?
    private var policySink: AnyCancellable?
    private var solidSink: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        ctl = Controller()
        mouse = MouseController()

        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.target = self
        item.button?.action = #selector(toggle)
        policySink = ctl.$policy.sink { [weak self] policy in
            let symbol = (policy ?? .balanced).symbol
            self?.item.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "MHelper")
        }

        panel = MenuPanel(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200),
                          styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false     // it draws a dark line around the glass
        panel.level = .statusBar
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.onCancel = { [weak self] in self?.hide() }
        panel.contentViewController = makeRoot()
        // The window's background is built once: rebuild it when the look changes.
        // The value arrives before the property is stored: set the glass flag from it here,
        // so the rebuilt panel (and every button redrawn after) uses the new look.
        solidSink = ctl.$solidPanels.dropFirst().sink { [weak self] solid in
            guard let self else { return }
            GlassSetting.solid = solid
            self.panel.contentViewController = self.makeRoot()
        }
        // The panel grows with its content (tabs, fan curves): keep it under the icon.
        NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: panel,
                                               queue: .main) { [weak self] _ in
            Task { @MainActor in self?.place() }
        }
    }

    private func makeRoot() -> NSViewController {
        NSHostingController(rootView: PanelView()
            .environmentObject(ctl)
            .environmentObject(mouse)
            .glassWindow())
    }

    @objc func toggle() {
        panel.isVisible ? hide() : show()
    }

    private func show() {
        ctl.startPolling()
        place()
        panel.makeKeyAndOrderFront(nil)
        // No field selected on opening; SwiftUI picks its first one after this.
        DispatchQueue.main.async { [weak self] in self?.panel.makeFirstResponder(nil) }
        outsideClicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in self?.hide() }
        }
    }

    private func hide() {
        panel.orderOut(nil)
        ctl.stopPolling()
        if let outsideClicks { NSEvent.removeMonitor(outsideClicks) }
        outsideClicks = nil
    }

    private func place() {
        guard let button = item.button, let window = button.window else { return }
        let icon = window.convertToScreen(button.convert(button.bounds, to: nil))
        let visible = (window.screen ?? NSScreen.main)?.visibleFrame ?? icon
        let x = min(max(icon.minX, visible.minX + 8), visible.maxX - panel.frame.width - 8)
        panel.setFrameTopLeftPoint(NSPoint(x: x, y: icon.minY - 4))
    }
}
