import AVFoundation
import Foundation

private enum CaptureEvent {
    case permission(Bool)
    case command(String?)
    case deviceFailure
    case streamFailure(Error)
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
func captureAndRecognize(language: String, model: String?, pauseMedia: Bool = false) async throws -> String? {
    let key = try model == nil ? "" : Soniox.key()
    if model != nil && key.isEmpty { throw Problem("Add a Soniox key in Settings.") }
    let (stream, events) = AsyncStream<CaptureEvent>.makeStream()
    let session = AVCaptureSession()
    let output = AVCaptureAudioDataOutput()
    let audioQueue = DispatchQueue(label: "local.tinyasr.voice.audio", qos: .userInteractive)
    var writer: MicrophoneWriter?
    var observers: [NSObjectProtocol] = []
    func stop() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        output.setSampleBufferDelegate(nil, queue: nil)
        if session.isRunning { session.stopRunning() }
        audioQueue.sync {}
    }
    let url: URL? = model == nil ? FileManager.default.temporaryDirectory
        .appendingPathComponent("Voice-\(UUID().uuidString).wav") : nil
    var hud: RecordingHUD?
    var preview: Task<Void, Never>?
    var soniox: Soniox.Stream?
    let media: MediaPause? = pauseMedia ? MediaPause() : nil
    defer {
        soniox?.cancel()
        preview?.cancel()
        hud?.hide()
        stop()
        writer?.close()
        if let url { try? FileManager.default.removeItem(at: url) }
        media?.resume()
        events.finish()
    }

    DispatchQueue.global().async { events.yield(.command(readLine())) }
    requestPermission(events)
    for await event in stream {
        switch event {
        case .permission(let granted):
            guard granted else {
                throw Problem("Allow microphone access in System Settings → Privacy & Security → Microphone.")
            }
            // Pause any active audio/video playback before opening the mic so
            // speaker audio stops cleanly before recording starts.
            media?.pauseIfPlaying()
            // Bind exactly one checked device for the entire press. Never follow
            // a new default input or reconnect to another source on disconnect.
            let device = try Microphone.selected()
            guard let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) else {
                throw Problem("Could not open the microphone. Check your input device.")
            }
            session.addInput(input)
            guard session.canAddOutput(output) else { throw Problem("Cannot read microphone audio.") }
            session.addOutput(output)
            if let model {
                // Start the WebSocket handshake in parallel with audio hardware startup.
                soniox = try Soniox.Stream(
                    model: model,
                    language: language,
                    key: key,
                    onCaption: { text in hud?.showCaption(text) },
                    onFailure: { error in events.yield(.streamFailure(error)) }
                )
            }
            writer = try MicrophoneWriter(url: url, onPCM: soniox.map { stream in { stream.push($0) } }) {
                events.yield(.deviceFailure)
            }
            output.setSampleBufferDelegate(writer, queue: audioQueue)
            let center = NotificationCenter.default
            observers = [
                center.addObserver(forName: AVCaptureDevice.wasDisconnectedNotification,
                                   object: device, queue: nil) { _ in events.yield(.deviceFailure) },
                center.addObserver(forName: AVCaptureSession.runtimeErrorNotification,
                                   object: session, queue: nil) { _ in events.yield(.deviceFailure) },
            ]
            await Task.detached { session.startRunning() }.value
            guard session.isRunning, device.isConnected, let channel = output.connection(with: .audio)?.audioChannels.first else {
                throw Problem("Could not start the microphone. Check your input device.")
            }
            hud = RecordingHUD()
            hud?.show { channel.averagePowerLevel }
            try FileHandle.standardOutput.write(contentsOf: Data("READY\n".utf8))
            if let url {
                preview = Task.detached(priority: .userInitiated) { [weak hud] in
                    // A failed preview must never interrupt recording.
                    try? await streamCaption(url, language: language) { [weak hud] text in
                        hud?.showCaption(text)
                    }
                }
            }
        case .command(nil), .command("quit"):
            return nil
        case .command("stop"):
            preview?.cancel()
            guard session.isRunning, let writer else {
                throw Problem("Microphone is not recording.")
            }
            hud?.showFinishing()
            stop()
            try writer.finish()
            if let soniox {
                return try await soniox.finish()
            }
            await preview?.value
            guard let url else { throw Problem("Recording unavailable.") }
            return try await Task.detached(priority: .userInitiated) {
                try recognize(url, language: language)
            }.value
        case .command:
            throw Problem("Expected stop or quit.")
        case .deviceFailure:
            throw Problem("Microphone recording ended unexpectedly. Check your input device.")
        case .streamFailure(let error):
            throw error
        }
    }
    return nil
}
