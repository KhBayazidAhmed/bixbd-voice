import AudioToolbox
import Foundation

// The recorder writes 16 kHz mono Int16 PCM. Ask Core Audio where the samples
// start and follow the growing file without trusting its unfinished length.
private func openRecording(_ url: URL) throws -> FileHandle {
    var file: AudioFileID?
    guard AudioFileOpenURL(url as CFURL, .readPermission, kAudioFileWAVEType, &file) == noErr,
          let file else { throw Problem("Recording header unavailable.") }
    defer { AudioFileClose(file) }
    var offset: Int64 = 0
    var size = UInt32(MemoryLayout.size(ofValue: offset))
    guard AudioFileGetProperty(file, kAudioFilePropertyDataOffset, &size, &offset) == noErr,
          offset > 0 else { throw Problem("Missing audio data offset.") }
    let handle = try FileHandle(forReadingFrom: url)
    try handle.seek(toOffset: UInt64(offset))
    return handle
}

private func nextSamples(_ input: FileHandle) async throws -> [Float] {
    while true {
        try Task.checkCancellation()
        if let bytes = try input.read(upToCount: 10_240), bytes.count >= 2 {
            return bytes.withUnsafeBytes { raw in
                raw.bindMemory(to: Int16.self).map { Float($0) / 32_768 }
            }
        }
        try await Task.sleep(for: .milliseconds(80))
    }
}

private struct LiveEvent: Decodable {
    let type: String
    let words: [Word]?
    let open: [Word]?
    let tail: [Word]?
}

struct Caption {
    private var committed: [Word] = []
    private var draft: [Word] = []

    mutating func update(_ data: Data) throws -> String {
        for event in try JSONDecoder().decode([LiveEvent].self, from: data) {
            switch event.type {
            case "commit":
                committed.append(contentsOf: event.words ?? [])
                committed = Array(committed.suffix(16))
                draft.removeAll()
            case "partial":
                // Each hypothesis supersedes the previous one, even mid-word.
                draft = Array(((event.open ?? []) + (event.tail ?? [])).suffix(16))
            default: break
            }
        }
        return (committed + draft).suffix(16).map(\.text).joined(separator: " ")
    }
}

// Only the HUD receives hypotheses. The full recording is decoded independently
// after release so a preview error or a wrong early language cannot affect paste.
func streamCaption(_ url: URL, language: String, show: @MainActor (String) -> Void) async throws {
    var handle: FileHandle?
    for _ in 0..<12 {
        try Task.checkCancellation()
        if let file = try? openRecording(url) { handle = file; break }
        try await Task.sleep(for: .milliseconds(100))
    }
    guard let input = handle else { throw Problem("Cannot read live recording.") }
    defer { try? input.close() }
    var code = language
    var samples: [Float] = []
    while code == "auto" {
        // 1.28 seconds at 16 kHz. Replay these samples into the selected model.
        while samples.count < 20_480 { samples += try await nextSamples(input) }
        if let detected = try? samples.withUnsafeBufferPointer(detect) {
            code = detected
        } else {
            // Keep a short overlap while waiting for speech after initial silence.
            samples = Array(samples.suffix(10_240))
        }
    }
    try Task.checkCancellation()
    let model = try loadModel(code)
    defer { tinyasr_free(model) }
    var error = [CChar](repeating: 0, count: 256)
    guard let session = tinyasr_session_new(model, code, nil, 4, 0, &error, 256)
    else { throw Problem("Live recognition unavailable.") }
    defer { tinyasr_session_free(session) }
    var caption = Caption()
    var last = ""
    while !Task.isCancelled {
        if samples.isEmpty { samples = try await nextSamples(input) }
        guard let json = tinyasr_session_push(session, samples, samples.count)
        else { throw Problem("Live recognition interrupted.") }
        samples.removeAll()
        if strcmp(json, "[]") == 0 { continue }
        let text = try caption.update(Data(bytes: json, count: strlen(json)))
        if text != last && !Task.isCancelled {
            last = text
            await show(text)
        }
    }
}
