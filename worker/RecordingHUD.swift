import AppKit

private final class RecordingPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class MeterView: NSView {
    private var levels = Array(repeating: CGFloat.zero, count: 15)

    func append(decibels: Float) {
        let level = CGFloat(max(0, min(1, (decibels + 58) / 50)))
        levels.removeFirst()
        levels.append(level)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let body = bounds.insetBy(dx: 0.75, dy: 0.75)
        let pill = NSBezierPath(roundedRect: body, xRadius: body.height / 2, yRadius: body.height / 2)
        NSColor(srgbRed: 0.09, green: 0.09, blue: 0.10, alpha: 0.98).setFill()
        pill.fill()
        NSColor(white: 1, alpha: 0.22).setStroke()
        pill.lineWidth = 0.75
        pill.stroke()

        NSColor(srgbRed: 1, green: 0.31, blue: 0.32, alpha: 1).setFill()
        NSBezierPath(ovalIn: NSRect(x: 15, y: bounds.midY - 4, width: 8, height: 8)).fill()
        for (index, level) in levels.enumerated() {
            let height = 3 + 20 * level * level
            let bar = NSRect(x: 35 + 4.8 * CGFloat(index), y: bounds.midY - height / 2,
                             width: 2.8, height: height)
            NSColor(white: 1, alpha: 0.56 + 0.43 * CGFloat(index) / 14).setFill()
            NSBezierPath(roundedRect: bar, xRadius: 1.4, yRadius: 1.4).fill()
        }
    }
}

@MainActor
final class RecordingHUD {
    private let panel: NSPanel
    private let meter: MeterView
    private var refresh: Task<Void, Never>?

    init() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        let bounds = NSRect(x: 0, y: 0, width: 120, height: 38)
        meter = MeterView(frame: bounds)
        panel = RecordingPanel(contentRect: bounds, styleMask: [.borderless, .nonactivatingPanel],
                               backing: .buffered, defer: false)
        panel.contentView = meter
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.animationBehavior = .none
    }

    func show(readDecibels: @escaping () -> Float) {
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) ?? NSScreen.main else { return }
        let area = screen.visibleFrame
        panel.setFrameOrigin(NSPoint(x: (area.midX - panel.frame.width / 2).rounded(), y: area.minY + 20))
        panel.orderFrontRegardless()
        refresh = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                meter.append(decibels: readDecibels())
                panel.displayIfNeeded()
                NSApp.updateWindows()
                try? await Task.sleep(for: .milliseconds(40))
            }
        }
    }

    func hide() {
        refresh?.cancel()
        refresh = nil
        panel.orderOut(nil)
    }
}
