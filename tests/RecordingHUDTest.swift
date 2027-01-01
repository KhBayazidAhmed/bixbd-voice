import AppKit

@main
struct RecordingHUDTest {
    @MainActor
    static func main() async throws {
        let hud = RecordingHUD()
        var samples = 0
        hud.show {
            samples += 1
            return samples.isMultiple(of: 2) ? -12 : -48
        }
        defer { hud.hide() }
        try await Task.sleep(for: .milliseconds(220))
        let panels = NSApp.windows.compactMap { $0 as? NSPanel }.filter { $0.ignoresMouseEvents }
        let meter = panels.first { $0.isVisible }!
        precondition(samples > 1 && !meter.canBecomeKey && !meter.canBecomeMain)
        hud.showCaption("আজকে")
        let caption = panels.first { $0.isVisible && $0 != meter }!
        let frame = caption.frame
        precondition(!caption.canBecomeKey && !caption.canBecomeMain)
        precondition(frame.minY > meter.frame.maxY && abs(frame.midX - meter.frame.midX) <= 1)
        let bubble = caption.contentView!.subviews.first!
        let initial = bubble.frame.width
        hud.showCaption("আজকে আমি বন্ধুদের সঙ্গে")
        hud.showCaption("আজকে আমি বন্ধুদের সঙ্গে বইমেলায় গিয়েছিলাম।")
        try await Task.sleep(for: .milliseconds(250))
        let expanded = bubble.frame.width
        precondition(expanded > initial && expanded <= frame.width)
        hud.showCaption("আজকে আমি")
        try await Task.sleep(for: .milliseconds(180))
        precondition(bubble.frame.width == expanded && caption.frame == frame)
        hud.dismiss()
        let stopped = samples
        hud.showCaption("Late draft")
        try await Task.sleep(for: .milliseconds(200))
        precondition(samples == stopped)
        precondition(panels.allSatisfy { !$0.isVisible || $0.alphaValue == 0 })
        hud.hide()
        precondition(panels.allSatisfy { !$0.isVisible })
        print("PASS: stable live captions, nonactivating meter and immediate stop")
    }
}
