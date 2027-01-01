import AVFoundation
import Foundation

@main
struct LiveTranscriptTest {
    @MainActor
    static func main() async throws {
        var line = Caption()
        func apply(_ json: String) throws -> String { try line.update(Data(json.utf8)) }
        let first = try apply(#"[{"type":"partial","open":[{"text":"বিশ্বাস"}],"tail":[]}]"#)
        let corrected = try apply(#"[{"type":"partial","open":[{"text":"বিশ্বের"}],"tail":[{"text":"প্রথম"}]}]"#)
        let next = try apply(#"[{"type":"commit","words":[{"text":"বিশ্বের"},{"text":"প্রথম"}]},{"type":"partial","open":[{"text":"ক্যামেরা"}],"tail":[]}]"#)
        precondition(first == "বিশ্বাস" && corrected == "বিশ্বের প্রথম" && next == "বিশ্বের প্রথম ক্যামেরা")
        for language in ["bn", "auto"] { try await check(language) }
    }

    // Add audio while the WAV is still open, as it is during a recording.
    @MainActor
    static func check(_ language: String) async throws {
        let source = URL(fileURLWithPath: "tests/samples/bn_bd_camera.wav")
        let audio = try AVAudioFile(forReading: source)
        let chunk = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: 2560)!
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("VoiceTest-\(UUID()).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        let writer = try AVAudioFile(forWriting: url, settings: audio.fileFormat.settings)
        var lines: [String] = []
        let preview = Task {
            try await streamCaption(url, language: language) { text in
                if !text.isEmpty { lines.append(text) }
            }
        }
        defer { preview.cancel() }
        while audio.framePosition < audio.length {
            try audio.read(into: chunk)
            try writer.write(from: chunk)
            try await Task.sleep(for: .milliseconds(50))
        }
        for _ in 0..<20 {
            if lines.last?.contains("কবে তৈরি") == true { break }
            try await Task.sleep(for: .milliseconds(80))
        }
        preview.cancel()
        do { try await preview.value } catch is CancellationError {}
        withExtendedLifetime(writer) {}
        guard lines.count >= 2, lines.last?.contains("বিশ্বের প্রথম ক্যামেরা কবে তৈরি") == true
        else { throw Problem("No usable live preview in \(language) mode: \(lines)") }
        print("PASS: \(language) — \(lines.count) live updates while WAV open")
    }
}
