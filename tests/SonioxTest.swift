import Foundation

@main
struct SonioxTest {
    static func main() throws {
        precondition(Soniox.languageHints(for: "bn") == ["bn", "en"])
        precondition(Soniox.languageHints(for: "auto") == ["bn", "en"])
        precondition(Soniox.languageHints(for: "en") == ["en"])

        let data = Data(#"{"tokens":[{"text":"আমি","is_final":true},{"text":" বলি","is_final":true},{"text":" draft","is_final":false},{"text":"<end>","is_final":true}]}"#.utf8)
        let reply = try JSONDecoder().decode(Soniox.Reply.self, from: data)

        var transcript = Soniox.Transcript()
        let first = try transcript.apply(reply)
        precondition(first == "আমি বলি draft")
        precondition(transcript.finalText == "আমি বলি")
        let secondData = Data(#"{"tokens":[{"text":" এখন","is_final":true},{"text":"<fin>","is_final":true},{"text":" চল","is_final":false}]}"#.utf8)
        let second = try transcript.apply(try JSONDecoder().decode(Soniox.Reply.self, from: secondData))
        precondition(second == "আমি বলি এখন চল")
        let doneData = Data(#"{"tokens":[{"text":" চলবে","is_final":true}],"finished":true}"#.utf8)
        let done = try transcript.apply(try JSONDecoder().decode(Soniox.Reply.self, from: doneData))
        precondition(done == "আমি বলি এখন চলবে")
        precondition(transcript.finalText == "আমি বলি এখন চলবে")

        // Verify preview trims to the most recent 16 words while keeping the full final text.
        var long = Soniox.Transcript()
        let twenty = (1...20).map { "w\($0)" }.joined(separator: " ")
        let longData = Data(#"{"tokens":[{"text":"\#(twenty)","is_final":true}]}"#.utf8)
        let preview = try long.apply(try JSONDecoder().decode(Soniox.Reply.self, from: longData))
        precondition(preview == (5...20).map { "w\($0)" }.joined(separator: " "))
        precondition(long.finalText == twenty)

        let error = Data(#"{"error_code":401,"error_message":"private details"}"#.utf8)
        do {
            _ = try transcript.apply(try JSONDecoder().decode(Soniox.Reply.self, from: error))
            fatalError("Expected an authentication error")
        } catch let issue as Problem {
            precondition(issue.localizedDescription == "Check your Soniox API key.")
        }

        // Verify private 0600 key storage round-trips and deletes cleanly.
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("VoiceKeyTest-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let keyURL = tmpDir.appendingPathComponent("soniox.key")
        let missing = try Soniox.loadKeyFile(at: keyURL)
        precondition(missing == nil)
        try Soniox.saveKeyFile("test-soniox-key", to: keyURL)
        let loaded = try Soniox.loadKeyFile(at: keyURL)
        precondition(loaded == "test-soniox-key")
        let attrs = try FileManager.default.attributesOfItem(atPath: keyURL.path)
        let perms = (attrs[.posixPermissions] as? NSNumber)?.intValue ?? -1
        precondition(perms == 0o600, "Expected 0600 permissions, got \(String(perms, radix: 8))")
        try Soniox.deleteKeyFile(at: keyURL)
        let deleted = try Soniox.loadKeyFile(at: keyURL)
        precondition(deleted == nil)
        print("Soniox response checks passed")
    }
}
