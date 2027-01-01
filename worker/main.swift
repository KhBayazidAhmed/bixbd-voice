import Foundation
import Darwin

signal(SIGPIPE, SIG_IGN)

do {
    let args = CommandLine.arguments
    if (3...4).contains(args.count), args[1] == "--settings" {
        let pauseMedia = args.count == 4 && args[3] == "1"
        if let json = try Soniox.settings(current: args[2], pauseMedia: pauseMedia) { print(json) }
        exit(0)
    }
    guard args.count >= 2, ["bn", "auto", "en"].contains(args[1]) else {
        throw Problem("Usage: VoiceWorker bn|auto|en [recording.wav]")
    }
    let language = args[1]
    if args.count == 3, !args[2].hasPrefix("--") {
        let result = try recognize(URL(fileURLWithPath: args[2]), language: language)
        try FileHandle.standardOutput.write(contentsOf: Data((result + "\n").utf8))
        exit(0)
    }
    var cloudModel: String?
    var pauseMedia = false
    var index = 2
    while index < args.count {
        switch args[index] {
        case "--soniox":
            guard index + 1 < args.count, Soniox.models.dropFirst().contains(args[index + 1]) else {
                throw Problem("Invalid Soniox model.")
            }
            cloudModel = args[index + 1]
            index += 2
        case "--pause-media":
            pauseMedia = true
            index += 1
        default:
            throw Problem("Usage: VoiceWorker bn|auto|en [recording.wav]")
        }
    }
    if let result = try await captureAndRecognize(language: language, model: cloudModel, pauseMedia: pauseMedia) {
        try FileHandle.standardOutput.write(contentsOf: Data((result + "\n").utf8))
    }
} catch {
    FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
    exit(1)
}
