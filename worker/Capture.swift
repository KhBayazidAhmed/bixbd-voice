import AVFoundation
import Foundation

private enum CaptureEvent {
    case permission(Bool)
    case command(String?)
    case deviceFailure
}

private final class RecorderDelegate: NSObject, AVAudioRecorderDelegate {
    let events: AsyncStream<CaptureEvent>.Continuation

    init(_ events: AsyncStream<CaptureEvent>.Continuation) {
        self.events = events
    }

    func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: Error?) {
        events.yield(.deviceFailure)
    }

    func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        events.yield(.deviceFailure)
    }
}

private func requestPermission(_ events: AsyncStream<CaptureEvent>.Continuation) {
    switch AVCaptureDevice.authorizationStatus(for: .audio) {
    case .authorized:
        events.yield(.permission(true))
    case .notDetermined:
        AVCaptureDevice.requestAccess(for: .audio) { events.yield(.permission($0)) }
    default:
        events.yield(.permission(false))
    }
}

/// Returns nil when the parent closes stdin or cancels the recording.
@MainActor
func captureAndRecognize(language: String) async throws -> String? {
    let (stream, events) = AsyncStream<CaptureEvent>.makeStream()
    let delegate = RecorderDelegate(events)
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("Voice-\(UUID().uuidString).wav")
    var recorder: AVAudioRecorder?
    var hud: RecordingHUD?
    var preview: Task<Void, Never>?
    defer {
        preview?.cancel()
        hud?.hide()
        recorder?.stop()
        try? FileManager.default.removeItem(at: url)
        events.finish()
        withExtendedLifetime(delegate) {}
    }

    DispatchQueue.global().async { events.yield(.command(readLine())) }
    requestPermission(events)
    for await event in stream {
        switch event {
        case .permission(let granted):
            guard granted else {
                throw Problem("Allow microphone access in System Settings → Privacy & Security → Microphone.")
            }
            guard AVCaptureDevice.default(for: .audio) != nil else {
                throw Problem("No microphone available. Connect one and try again.")
            }
            let settings: [String: Any] = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: 16_000,
                AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false,
            ]
            do {
                recorder = try AVAudioRecorder(url: url, settings: settings)
            } catch {
                throw Problem("Could not open the microphone. Check your input device.")
            }
            recorder?.delegate = delegate
            recorder?.isMeteringEnabled = true
            guard let active = recorder, active.record() else {
                throw Problem("Could not start the microphone. Check your input device.")
            }
            hud = RecordingHUD()
            hud?.show {
                active.updateMeters()
                return active.averagePower(forChannel: 0)
            }
            try FileHandle.standardOutput.write(contentsOf: Data("READY\n".utf8))
            preview = Task.detached(priority: .userInitiated) { [weak hud] in
                // A failed preview must never interrupt recording.
                try? await streamCaption(url, language: language) { [weak hud] text in
                    hud?.showCaption(text)
                }
            }
        case .command(nil), .command("quit"):
            return nil
        case .command("stop"):
            preview?.cancel()
            hud?.hide()
            hud = nil
            guard let active = recorder, active.isRecording else {
                throw Problem("Microphone is not recording.")
            }
            active.stop()
            recorder = nil
            await preview?.value
            return try recognize(url, language: language)
        case .command:
            throw Problem("Expected stop or quit.")
        case .deviceFailure:
            throw Problem("Microphone recording ended unexpectedly. Check your input device.")
        }
    }
    return nil
}
