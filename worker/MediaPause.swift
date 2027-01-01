import AppKit
import CoreAudio
import Darwin
import Foundation

/// Pauses active macOS media playback while dictation runs and resumes it on exit.
/// Never starts playback if nothing was playing.
final class MediaPause {
    private static let kMRPlay: UInt32 = 0
    private static let kMRPause: UInt32 = 1

    private typealias GetIsPlaying = @convention(c) (DispatchQueue, @escaping @convention(block) (Bool) -> Void) -> Void
    private typealias SendCommand = @convention(c) (UInt32, CFDictionary?) -> Bool

    private static let handle = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY)
    private static let getIsPlayingFn: GetIsPlaying? = {
        guard let handle, let sym = dlsym(handle, "MRMediaRemoteGetNowPlayingApplicationIsPlaying") else { return nil }
        return unsafeBitCast(sym, to: GetIsPlaying.self)
    }()
    private static let sendCommandFn: SendCommand? = {
        guard let handle, let sym = dlsym(handle, "MRMediaRemoteSendCommand") else { return nil }
        return unsafeBitCast(sym, to: SendCommand.self)
    }()

    private var paused = false
    private var usedMediaRemote = false

    static func defaultOutputIsRunning() -> Bool {
        var device = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &device) == noErr,
              device != 0 else { return false }
        var running: UInt32 = 0
        var runSize = UInt32(MemoryLayout<UInt32>.size)
        var runAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        return AudioObjectGetPropertyData(device, &runAddr, 0, nil, &runSize, &running) == noErr && running != 0
    }

    private static func mediaIsPlaying() -> Bool {
        if let getIsPlayingFn {
            let sem = DispatchSemaphore(value: 0)
            var playing = false
            getIsPlayingFn(.global(qos: .userInitiated)) { result in
                playing = result
                sem.signal()
            }
            if sem.wait(timeout: .now() + .milliseconds(150)) == .success {
                return playing
            }
        }
        return defaultOutputIsRunning()
    }

    private static func postMediaToggleKey() {
        // NX_KEYTYPE_PLAY (16): key down (0xA) then key up (0xB).
        for state in [0xA, 0xB] {
            let data1 = (16 << 16) | (state << 8)
            guard let event = NSEvent.otherEvent(
                with: .systemDefined,
                location: .zero,
                modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state << 8)),
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                subtype: 8,
                data1: data1,
                data2: -1
            )?.cgEvent else { continue }
            event.post(tap: .cgSessionEventTap)
        }
    }

    func pauseIfPlaying() {
        guard !paused, MediaPause.mediaIsPlaying() else { return }
        if let send = MediaPause.sendCommandFn, send(MediaPause.kMRPause, nil) {
            usedMediaRemote = true
            paused = true
        } else if MediaPause.defaultOutputIsRunning() {
            MediaPause.postMediaToggleKey()
            usedMediaRemote = false
            paused = true
        }
    }

    func resume() {
        guard paused else { return }
        paused = false
        if usedMediaRemote, let send = MediaPause.sendCommandFn {
            _ = send(MediaPause.kMRPlay, nil)
            // Allow the asynchronous XPC command to reach mediaremoted before process exit.
            usleep(60_000)
        } else {
            MediaPause.postMediaToggleKey()
            usleep(30_000)
        }
    }
}
