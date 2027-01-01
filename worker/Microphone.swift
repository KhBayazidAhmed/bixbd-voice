import AVFoundation
import CoreAudio

enum Microphone {
    // A virtual input can call itself a microphone. Require a hardware transport
    // and exclude named loopback channels exposed by physical audio interfaces.
    static func allows(transport: UInt32, name: String) -> Bool {
        switch transport {
        case kAudioDeviceTransportTypeBuiltIn, kAudioDeviceTransportTypeUSB,
             kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE,
             kAudioDeviceTransportTypeFireWire, kAudioDeviceTransportTypeThunderbolt,
             kAudioDeviceTransportTypeContinuityCaptureWired, kAudioDeviceTransportTypeContinuityCaptureWireless:
            let id = name.lowercased().filter { $0.isLetter || $0.isNumber }
            return !["loopback", "stereomix", "systemaudio", "whatyouhear", "whatuhear",
                     "blackhole", "soundflower", "virtual", "vbcable"].contains(where: id.contains)
        default:
            return false
        }
    }

    static func selected() throws -> AVCaptureDevice {
        guard let device = AVCaptureDevice.default(for: .audio), device.isConnected else {
            throw Problem("No microphone available. Connect one and try again.")
        }
        guard device.deviceType == .microphone,
              allows(transport: UInt32(bitPattern: device.transportType), name: device.localizedName)
        else { throw Problem("Select a physical mic in System Settings → Sound → Input.") }
        return device
    }
}

// Converts microphone samples to 16 kHz mono Int16 PCM, optionally writing a
// WAV file (offline mode) and/or streaming raw PCM chunks (Soniox mode).
final class MicrophoneWriter: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate {
    private let file: AVAudioFile?
    private let targetFormat: AVAudioFormat
    private var converter: AVAudioConverter?
    private let onPCM: ((Data) -> Void)?
    private let onFailure: () -> Void
    private var closed = false

    init(url: URL? = nil, onPCM: ((Data) -> Void)? = nil, onFailure: @escaping () -> Void) throws {
        let wav = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000,
                                channels: 1, interleaved: true)!
        targetFormat = wav
        if let url {
            file = try AVAudioFile(forWriting: url, settings: wav.settings,
                                   commonFormat: .pcmFormatInt16, interleaved: true)
        } else {
            file = nil
        }
        self.onPCM = onPCM
        self.onFailure = onFailure
    }

    private func write(_ buffer: AVAudioPCMBuffer) throws {
        if let file { try file.write(from: buffer) }
        if let onPCM, buffer.frameLength > 0, let samples = buffer.int16ChannelData {
            onPCM(Data(bytes: samples[0], count: Int(buffer.frameLength) * MemoryLayout<Int16>.size))
        }
    }

    // Caller stops and drains the capture delegate queue before close() or finish().
    func close() {
        guard !closed else { return }
        closed = true
        file?.close()
    }

    func finish() throws {
        guard !closed else { throw Problem("Microphone recording failed.") }
        defer { close() }
        if let converter {
            // Flush any frames held back by the resampler at key release.
            while try convert(nil, using: converter, capacity: 4096) == .haveData {}
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard !closed else { return }
        do { try append(sampleBuffer) }
        catch { close(); onFailure() }
    }

    func append(_ sample: CMSampleBuffer) throws {
        let frames = CMSampleBufferGetNumSamples(sample)
        guard frames > 0 else { return }
        guard let description = sample.formatDescription,
              description.audioStreamBasicDescription?.mFormatID == kAudioFormatLinearPCM else {
            throw Problem("Unexpected microphone audio format.")
        }
        let format = AVAudioFormat(cmAudioFormatDescription: description)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames))
        else { throw Problem("Cannot allocate microphone buffer.") }
        buffer.frameLength = buffer.frameCapacity
        guard CMSampleBufferCopyPCMDataIntoAudioBufferList(sample, at: 0, frameCount: Int32(frames),
                                                          into: buffer.mutableAudioBufferList) == noErr
        else { throw Problem("Cannot read microphone audio.") }
        try append(buffer)
    }

    func append(_ buffer: AVAudioPCMBuffer) throws {
        guard !closed, buffer.frameLength > 0 else { return }
        let format = buffer.format
        let target = targetFormat
        if format == target {
            try write(buffer)
            return
        }
        // Keep the resampler across buffers. Select only the first input channel
        // so a multichannel interface cannot mix extra return channels into speech.
        if converter?.inputFormat != format {
            converter = AVAudioConverter(from: format, to: target)
            converter?.channelMap = [0]
        }
        let capacity = AVAudioFrameCount(ceil(Double(buffer.frameLength) * target.sampleRate / format.sampleRate)) + 1
        guard let converter else { throw Problem("Cannot convert microphone audio.") }
        _ = try convert(buffer, using: converter, capacity: capacity)
    }

    private func convert(_ buffer: AVAudioPCMBuffer?, using converter: AVAudioConverter,
                         capacity: AVAudioFrameCount) throws -> AVAudioConverterOutputStatus {
        guard let mono = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity)
        else { throw Problem("Cannot convert microphone audio.") }
        var consumed = false
        var error: NSError?
        let status = converter.convert(to: mono, error: &error) { _, state in
            guard let buffer else { state.pointee = .endOfStream; return nil }
            if consumed { state.pointee = .noDataNow; return nil }
            consumed = true
            state.pointee = .haveData
            return buffer
        }
        guard status != .error else { throw error ?? Problem("Cannot convert microphone audio.") }
        if mono.frameLength > 0 { try write(mono) }
        return status
    }
}
