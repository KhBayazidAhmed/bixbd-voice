import Foundation
import Darwin

signal(SIGPIPE, SIG_IGN)

do {
    let args = CommandLine.arguments
    if args.count == 3, args[1] == "--settings" {
        if let model = try Soniox.settings(current: args[2]) { print(model) }
        exit(0)
    }
    let cloud = args.count == 4 && args[2] == "--soniox" && Soniox.models.dropFirst().contains(args[3])
    guard cloud || (2...3).contains(args.count), ["bn", "auto", "en"].contains(args[1]) else {
        throw Problem("Usage: VoiceWorker bn|auto|en [recording.wav]")
    }
    let result: String?
    if args.count == 3 {
        result = try recognize(URL(fileURLWithPath: args[2]), language: args[1])
    } else {
        result = try await captureAndRecognize(language: args[1], model: cloud ? args[3] : nil)
    }
    if let result {
        try FileHandle.standardOutput.write(contentsOf: Data((result + "\n").utf8))
    }
} catch {
    FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
    exit(1)
}
