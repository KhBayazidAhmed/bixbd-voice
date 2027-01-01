import AVFoundation
import Foundation

struct Problem: LocalizedError {
    let errorDescription: String?
    init(_ reason: String) { errorDescription = reason }
}

private let models: URL = {
    if let bundled = Bundle.main.executableURL?.deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Resources/models"),
       FileManager.default.fileExists(atPath: bundled.path) { return bundled }
    return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".tinyasr-app/models")
}()
private let vad = models.appendingPathComponent("silero_vad.onnx")
private let invalidModel = Problem("Model missing or damaged. Reinstall Voice.")

func detect(_ pcm: UnsafeBufferPointer<Float>) throws -> String {
    guard let data = try? Data(contentsOf: models.appendingPathComponent("tinylid.bin"), options: .mappedIfSafe),
          let weights = try? Data(contentsOf: vad, options: .mappedIfSafe),
          let lid = data.withUnsafeBytes({ tinylid_load($0.bindMemory(to: UInt8.self).baseAddress, $0.count) })
    else { throw invalidModel }
    defer { tinylid_free(lid) }
    let ok = weights.withUnsafeBytes { tinylid_set_vad(lid, $0.bindMemory(to: UInt8.self).baseAddress, $0.count) }
    guard ok == 0 else { throw invalidModel }
    tinylid_set_threads(lid, 4)
    var code = [CChar](repeating: 0, count: 32)
    guard tinylid_detect(lid, pcm.baseAddress, pcm.count, "bn,en", &code, 32, nil) == 1
    else { throw Problem("No speech detected.") }
    return String(cString: code)
}

struct Word: Decodable { let text: String }

func loadModel(_ code: String) throws -> OpaquePointer {
    guard code == "bn" || code == "en" else { throw Problem("Select bn, en or auto.") }
    let path = models.appendingPathComponent(code == "bn" ? "bn.tzf" : "en-ru-uk.tzf")
    var error = [CChar](repeating: 0, count: 256)
    guard let model = tinyasr_load_file(path.path, vad.path, &error, 256) else { throw invalidModel }
    tinyasr_set_threads(model, 4)
    return model
}

func recognize(_ url: URL, language: String) throws -> String {
    let audio = try AVAudioFile(forReading: url)
    let format = audio.processingFormat
    guard audio.length > 0 else { throw Problem("Recording was empty.") }
    let capacity = AVAudioFrameCount(min(audio.length, 16_000 * 30))
    guard format.sampleRate == 16000, format.channelCount == 1,
          let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity)
    else { throw Problem("Expected 16 kHz mono audio.") }
    // TinyASR consumes each slice synchronously. Reuse the AVFoundation storage
    // only after the previous chunk has been submitted in full.
    defer { withExtendedLifetime(buffer) {} }
    func readChunk() throws -> UnsafeBufferPointer<Float> {
        if audio.framePosition >= audio.length { return .init(start: nil, count: 0) }
        try audio.read(into: buffer)
        guard let samples = buffer.floatChannelData else { throw Problem("Cannot read PCM.") }
        return .init(start: samples[0], count: Int(buffer.frameLength))
    }
    var pcm = try readChunk()
    guard !pcm.isEmpty else { throw Problem("Recording was empty.") }
    let code = try language == "auto" ? detect(pcm) : language
    let model = try loadModel(code)
    defer { tinyasr_free(model) }
    var error = [CChar](repeating: 0, count: 256)
    var words: [String] = []
    let decoder = JSONDecoder()

    // The full-context decoder can collapse repeated sentences. Reset it only
    // across sustained quiet, keeping the model loaded and all samples intact.
    var file: OpaquePointer?
    defer { if let file { tinyasr_file_free(file) } }

    func push(_ slice: Slice<UnsafeBufferPointer<Float>>? = nil, finish: Bool) throws {
        if file == nil { file = tinyasr_file_new(model, code, 4, &error, 256) }
        guard let current = file else { throw Problem(String(cString: error)) }
        if let slice {
            let frames = UnsafeBufferPointer(rebasing: slice)
            tinyasr_file_push(current, frames.baseAddress, frames.count)
        }
        if finish { tinyasr_file_finish(current) }
        while let json = tinyasr_file_next(current) {
            let batch = try decoder.decode([Word].self, from: Data(bytes: json, count: strlen(json)))
            for word in batch { words.append(word.text) }
        }
        if finish {
            tinyasr_file_free(current)
            file = nil
        }
    }

    var quiet = 0
    var hasSound = false
    while !pcm.isEmpty {
        var start = 0
        for i in pcm.indices {
            if abs(pcm[i]) >= 0.005 {
                quiet = 0
                hasSound = true
            } else {
                quiet += 1
                if hasSound && quiet == 12_800 { // 800 ms at 16 kHz
                    try push(pcm[start...i], finish: true)
                    start = i + 1
                    hasSound = false
                }
            }
        }
        if start < pcm.count { try push(pcm[start...], finish: false) }
        pcm = try readChunk()
    }
    if file != nil { try push(finish: true) }
    let text = words.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { throw Problem("No speech detected.") }
    return code == "bn" ? text.replacingOccurrences(of: "।.", with: "।") : text
}
