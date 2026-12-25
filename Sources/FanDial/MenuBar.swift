import AppKit
import SwiftUI

private final class Panel: NSPanel {
    var onEscape: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onEscape?() }
}

/// The menu bar item and the panel that opens below it.
@MainActor
final class MenuBar: NSObject {
    private let model: FanModel
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let panel: Panel
    private var outsideClicks: Any?
    private var closedAt = ContinuousClock.now - .seconds(1)

    init(model: FanModel) {
        self.model = model
        panel = Panel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        super.init()

        panel.contentViewController = NSHostingController(rootView: PanelView(model: model))
        panel.onEscape = { [weak self] in self?.close() }
        panel.level = .popUpMenu
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]

        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.imagePosition = .imageLeading
        item.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        redraw()
    }

    func open() {
        guard !panel.isVisible else { return }
        model.panelOpened()
        place()
        panel.makeKeyAndOrderFront(nil)
        watchOutsideClicks()
    }

    @objc private func toggle() {
        if panel.isVisible {
            close()
        } else if closedAt.duration(to: .now) > .milliseconds(300) { // The click that closed it also lands here.
            open()
        }
    }

    private func close() {
        panel.close()
        model.panelClosed()
        closedAt = .now
        watchOutsideClicks()
    }

    /// Closes the panel on a click elsewhere, except in the administrator prompt.
    private func watchOutsideClicks() {
        let isNeeded = panel.isVisible && model.helper != .installing
        if isNeeded, outsideClicks == nil {
            outsideClicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                MainActor.assumeIsolated { self?.close() }
            }
        } else if !isNeeded, let monitor = outsideClicks {
            NSEvent.removeMonitor(monitor)
            outsideClicks = nil
        }
    }

    /// Below the menu bar item, or in the top right corner when the item is hidden behind the notch.
    private func place() {
        let size = panel.contentView?.fittingSize ?? .zero
        let window = item.button?.window
        guard let screen = window?.screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        let anchor = window.map(\.frame).flatMap { visible.minX...visible.maxX ~= $0.midX ? $0.midX : nil }
        let x = (anchor ?? visible.maxX) - size.width / 2
        let origin = NSPoint(
            x: min(max(x, visible.minX + 8), visible.maxX - size.width - 8),
            y: visible.maxY - size.height - 6
        )
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
    }

    /// Redraws the menu bar item now and whenever the model changes.
    private func redraw() {
        watchOutsideClicks()
        if panel.isVisible, panel.contentView?.fittingSize != panel.frame.size { place() }
        withObservationTracking {
            _ = model.helper
            let isFixed = model.activeMode != .auto
            let image = NSImage(
                systemSymbolName: isFixed ? "fanblades.fill" : "fanblades",
                accessibilityDescription: isFixed ? "Fans at fixed speed" : "Fans on auto"
            )
            item.button?.image = image
            let speeds = model.fans.map(\.speed)
            let average = speeds.reduce(0, +) / Double(max(speeds.count, 1))
            item.button?.title = speeds.isEmpty ? "" : " \(Int((average / 100).rounded()) * 100)"
        } onChange: { [weak self] in
            Task { @MainActor in self?.redraw() }
        }
    }
}
