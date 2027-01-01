import AppKit
import QuartzCore

private final class RecordingPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    static func floating(_ rect: NSRect) -> RecordingPanel {
        let panel = RecordingPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
                                   backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.animationBehavior = .none
        return panel
    }

    func reveal(animated: Bool) {
        alphaValue = animated ? 0.35 : 1
        orderFrontRegardless()
        if animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.10
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                animator().alphaValue = 1
            }
        }
    }
}

private final class MeterView: NSView {
    private let dot = CALayer()
    private var bars: [CALayer] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        dot.frame = CGRect(x: 15, y: bounds.midY - 4, width: 8, height: 8)
        dot.cornerRadius = 4
        dot.backgroundColor = NSColor(srgbRed: 1, green: 0.31, blue: 0.32, alpha: 1).cgColor
        layer?.addSublayer(dot)
        for i in 0..<15 {
            let bar = CALayer()
            bar.position = CGPoint(x: 36.4 + 4.8 * CGFloat(i), y: bounds.midY)
            bar.bounds = CGRect(x: 0, y: 0, width: 2.8, height: 3)
            bar.cornerRadius = 1.4
            bar.backgroundColor = NSColor(white: 1, alpha: 0.56 + 0.43 * CGFloat(i) / 14).cgColor
            layer?.addSublayer(bar)
            bars.append(bar)
        }
    }

    required init?(coder: NSCoder) { nil }

    func append(decibels: Float, animated: Bool) {
        let level = CGFloat(max(0, min(1, (decibels + 58) / 50)))
        // Sample the microphone at 25 Hz. Core Animation interpolates between
        // real samples at the display rate without redrawing the entire panel.
        CATransaction.begin()
        CATransaction.setDisableActions(!animated)
        CATransaction.setAnimationDuration(0.04)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .linear))
        for i in bars.indices {
            let height = i == bars.count - 1 ? 3 + 20 * level * level : bars[i + 1].bounds.height
            if bars[i].bounds.height != height { bars[i].bounds.size.height = height }
        }
        CATransaction.commit()
    }

    func setFinishing(animated: Bool) {
        let accent = NSColor(srgbRed: 0.22, green: 0.78, blue: 0.92, alpha: 1).cgColor
        CATransaction.begin()
        CATransaction.setDisableActions(!animated)
        CATransaction.setAnimationDuration(0.12)
        dot.backgroundColor = accent
        for (i, bar) in bars.enumerated() {
            bar.backgroundColor = NSColor(srgbRed: 0.55, green: 0.88, blue: 0.96,
                                          alpha: 0.50 + 0.45 * CGFloat(i) / 14).cgColor
            bar.bounds.size.height = animated ? 4 : 5
        }
        CATransaction.commit()
        guard animated else { return }
        let pulse = CABasicAnimation(keyPath: "opacity")
        pulse.fromValue = 1.0
        pulse.toValue = 0.35
        pulse.duration = 0.45
        pulse.autoreverses = true
        pulse.repeatCount = .infinity
        pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        dot.add(pulse, forKey: "finishing")
        for (i, bar) in bars.enumerated() {
            let wave = CABasicAnimation(keyPath: "bounds.size.height")
            wave.fromValue = 4.0
            wave.toValue = 12.0
            wave.duration = 0.45
            wave.timeOffset = Double(i) * 0.04
            wave.autoreverses = true
            wave.repeatCount = .infinity
            wave.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            bar.add(wave, forKey: "finishing")
        }
    }
}

@MainActor
final class RecordingHUD {
    private let panel: RecordingPanel
    private let meter: MeterView
    private let caption: RecordingPanel
    private let bubble: NSView
    private let line: NSTextField
    private var refresh: Task<Void, Never>?
    private let animated = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

    init() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        let bounds = NSRect(x: 0, y: 0, width: 120, height: 38)
        meter = MeterView(frame: bounds)
        panel = RecordingPanel.floating(bounds)
        panel.contentView = meter
        caption = RecordingPanel.floating(bounds)
        bubble = NSView(frame: bounds)
        for view in [meter, bubble] {
            view.wantsLayer = true
            view.layer?.cornerRadius = view === meter ? 19 : 13
            view.layer?.backgroundColor = NSColor(white: 0.09, alpha: 0.98).cgColor
            view.layer?.borderWidth = 0.75
            view.layer?.borderColor = NSColor.white.withAlphaComponent(0.22).cgColor
            view.layer?.masksToBounds = true
        }
        line = NSTextField(labelWithString: "")
        line.font = .systemFont(ofSize: 17)
        line.textColor = .white
        line.alignment = .center
        line.maximumNumberOfLines = 1
        line.lineBreakMode = .byTruncatingHead
        line.autoresizingMask = [.width, .minYMargin, .maxYMargin]
        bubble.addSubview(line)
        caption.contentView?.wantsLayer = true
        caption.contentView?.addSubview(bubble)
    }

    func showCaption(_ text: String) {
        guard refresh != nil, panel.isVisible else { return }
        guard !text.isEmpty else { caption.orderOut(nil); return }
        line.stringValue = text
        let size = line.intrinsicContentSize
        // Keep the window still and grow only its background. A corrected
        // hypothesis can be shorter than the previous one, even mid-word.
        let limit = caption.frame.width
        let width = min(limit, max(caption.isVisible ? bubble.frame.width : 0, ceil(size.width) + 44))
        let height = max(42, ceil(size.height) + 16)
        let frame = NSRect(x: ((limit - width) / 2).rounded(), y: 0, width: width, height: height)
        if caption.isVisible && animated && frame != bubble.frame {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.12
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                bubble.animator().frame = frame
            }
        } else {
            bubble.frame = frame
        }
        line.frame = NSRect(x: 16, y: ((bubble.bounds.height - size.height) / 2).rounded(),
                            width: bubble.bounds.width - 32, height: ceil(size.height))
        if !caption.isVisible {
            caption.reveal(animated: animated)
            NSLog("Voice preview visible")
        }
        caption.displayIfNeeded()
    }

    func show(readDecibels: @escaping () -> Float) {
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) ?? NSScreen.main else { return }
        let area = screen.visibleFrame
        panel.setFrameOrigin(NSPoint(x: (area.midX - panel.frame.width / 2).rounded(), y: area.minY + 20))
        let width = min(560, area.width - 40)
        caption.setFrame(NSRect(x: (area.midX - width / 2).rounded(), y: panel.frame.maxY + 8,
                                width: width, height: 56), display: false)
        panel.reveal(animated: animated)
        refresh = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                meter.append(decibels: readDecibels(), animated: animated)
                CATransaction.flush()
                try? await Task.sleep(for: .milliseconds(40))
            }
        }
    }

    // Keep subtle visual feedback while final transcription completes.
    func showFinishing() {
        refresh?.cancel()
        refresh = nil
        guard panel.isVisible else { return }
        meter.setFinishing(animated: animated)
        if caption.isVisible {
            if animated {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.10
                    caption.animator().alphaValue = 0.78
                }
            } else {
                caption.alphaValue = 0.78
            }
        }
    }

    func hide() {
        refresh?.cancel()
        refresh = nil
        caption.orderOut(nil)
        panel.orderOut(nil)
    }
}
