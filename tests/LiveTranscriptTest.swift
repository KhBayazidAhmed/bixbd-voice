import AVFoundation
import Foundation
import CoreAudio

@main
struct LiveTranscriptTest {
    @MainActor
    static func main() async throws {
        for transport in [kAudioDeviceTransportTypeBuiltIn, kAudioDeviceTransportTypeBluetooth,
                          kAudioDeviceTransportTypeUSB] {
            precondition(Microphone.allows(transport: transport, name: "External Microphone"))
            for name in ["Loop-back 1/2", "Stereo Mix", "System Audio", "BlackHole 2ch"] {
                precondition(!Microphone.allows(transport: transport, name: name))
            }
        }
        for transport in [kAudioDeviceTransportTypeUnknown, kAudioDeviceTransportTypeVirtual,
                          kAudioDeviceTransportTypeAggregate, kAudioDeviceTransportTypeHDMI,
                          kAudioDeviceTransportTypeAirPlay] {
            precondition(!Microphone.allows(transport: transport, name: "External Microphone"))
        }
        print("PASS: physical microphones accepted, virtual and mixed inputs refused")
        try checkReturnChannel()
        var line = Caption()
        func apply(_ json: String) throws -> String { try line.update(Data(json.utf8)) }
        let first = try apply(#"[{"type":"partial","open":[{"text":"বিশ্বাস"}],"tail":[]}]"#)
        let corrected = try apply(#"[{"type":"partial","open":[{"text":"বিশ্বের"}],"tail":[{"text":"প্রথম"}]}]"#)
        let next = try apply(#"[{"type":"commit","words":[{"text":"বিশ্বের"},{"text":"প্রথম"}]},{"type":"partial","open":[{"text":"ক্যামেরা"}],"tail":[]}]"#)
        precondition(first == "বিশ্বাস" && corrected == "বিশ্বের প্রথম" && next == "বিশ্বের প্রথম ক্যামেরা")
        for language in ["bn", "auto"] { try await check(language) }
    }

    // Exercise the same PCM writer as the capture delegate without opening a mic.
    static func sample(_ pcm: AVAudioPCMBuffer) throws -> CMSampleBuffer {
        var result: CMSampleBuffer?
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: CMTimeScale(pcm.format.sampleRate)),
                                        presentationTimeStamp: .zero, decodeTimeStamp: .invalid)
        var size = Int(pcm.format.streamDescription.pointee.mBytesPerFrame)
        guard CMSampleBufferCreate(allocator: nil, dataBuffer: nil, dataReady: false,
                                   makeDataReadyCallback: nil, refcon: nil,
                                   formatDescription: pcm.format.formatDescription,
                                   sampleCount: Int(pcm.frameLength), sampleTimingEntryCount: 1,
                                   sampleTimingArray: &timing, sampleSizeEntryCount: 1,
                                   sampleSizeArray: &size, sampleBufferOut: &result) == noErr,
              let result,
              CMSampleBufferSetDataBufferFromAudioBufferList(result, blockBufferAllocator: nil,
                  blockBufferMemoryAllocator: nil, flags: 0, bufferList: pcm.audioBufferList) == noErr,
              CMSampleBufferSetDataReady(result) == noErr
        else { throw Problem("Could not prepare test audio.") }
        return result
    }

    // Simulate a 48 kHz stereo interface with a separate return channel.
    static func stereo(_ chunk: AVAudioPCMBuffer) -> AVAudioPCMBuffer {
        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
        let result = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunk.frameLength * 3)!
        result.frameLength = result.frameCapacity
        for i in 0..<Int(result.frameLength) {
            result.floatChannelData![0][i] = Float(chunk.int16ChannelData![0][i / 3]) / 32768
            result.floatChannelData![1][i] = i.isMultiple(of: 24) ? 1 : 0
        }
        return result
    }

    static func checkReturnChannel() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("VoiceTest-\(UUID()).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        let writer = try MicrophoneWriter(url: url) { fatalError("Microphone writer failed") }
        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
        let input = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4800)!
        input.frameLength = input.frameCapacity
        for i in 0..<Int(input.frameLength) {
            input.floatChannelData![0][i] = 0
            input.floatChannelData![1][i] = i % 48 < 24 ? 1 : -1
        }
        try writer.append(sample(input))
        try writer.finish()
        let file = try AVAudioFile(forReading: url)
        let result = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 2000)!
        try file.read(into: result)
        let samples = UnsafeBufferPointer(start: result.floatChannelData![0], count: Int(result.frameLength))
        guard samples.count == 1600, samples.allSatisfy({ abs($0) < 0.0001 })
        else { throw Problem("Expected 100 ms of silence, got \(samples.count) frames.") }
        // Verify in-memory PCM streaming mode (used by Soniox) needs no WAV file on disk.
        var streamed = Data()
        let memoryWriter = try MicrophoneWriter(url: nil, onPCM: { streamed.append($0) }) {
            fatalError("In-memory writer failed")
        }
        try memoryWriter.append(sample(input))
        try memoryWriter.finish()
        precondition(streamed.count == 1600 * MemoryLayout<Int16>.size)
        print("PASS: silent mic stays silent with audio on the second channel")
    }

    // Add audio while the WAV is still open, as it is during a recording.
    @MainActor
    static func check(_ language: String) async throws {
        let source = URL(fileURLWithPath: "tests/samples/bn_bd_camera.wav")
        let audio = try AVAudioFile(forReading: source, commonFormat: .pcmFormatInt16, interleaved: true)
        let chunk = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: 2560)!
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("VoiceTest-\(UUID()).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        let writer = try MicrophoneWriter(url: url) { fatalError("Microphone writer failed") }
        var lines: [String] = []
        let preview = Task {
            try await streamCaption(url, language: language) { text in
                if !text.isEmpty { lines.append(text) }
            }
        }
        defer { preview.cancel() }
        while audio.framePosition < audio.length {
            try audio.read(into: chunk)
            try writer.append(sample(language == "auto" ? stereo(chunk) : chunk))
            try await Task.sleep(for: .milliseconds(50))
        }
        for _ in 0..<20 {
            if lines.last?.contains("কবে তৈরি") == true { break }
            try await Task.sleep(for: .milliseconds(80))
        }
        preview.cancel()
        do { try await preview.value } catch is CancellationError {}
        try writer.finish()
        let final = try recognize(url, language: language)
        precondition(final.contains("বিশ্বের প্রথম ক্যামেরা কবে তৈরি"))
        guard lines.count >= 2, lines.last?.contains("বিশ্বের প্রথম ক্যামেরা কবে তৈরি") == true
        else { throw Problem("No usable live preview in \(language) mode: \(lines)") }
        print("PASS: \(language) — \(lines.count) live updates while WAV open")
    }
}
