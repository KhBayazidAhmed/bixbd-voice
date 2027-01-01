import Foundation
import Darwin

signal(SIGPIPE, SIG_IGN)

do {
    let args = CommandLine.arguments
    guard (2...3).contains(args.count), ["bn", "auto", "en"].contains(args[1]) else {
        throw Problem("Usage: VoiceWorker bn|auto|en [recording.wav]")
    }
    let result: String?
    if args.count == 3 {
        result = try recognize(URL(fileURLWithPath: args[2]), language: args[1])
    } else {
        result = try await captureAndRecognize(language: args[1])
    }
    if let result {
        try FileHandle.standardOutput.write(contentsOf: Data((result + "\n").utf8))
    }
} catch {
    FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
    exit(1)
}
