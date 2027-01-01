import AppKit
import Darwin
import Security

enum Soniox {
    static let models = ["offline", "stt-rt-v6", "stt-rt-v5"]
    private static let keyFile = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".tinyasr-app/soniox.key")
    private static let legacyItem: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "BixBD Voice · Soniox",
        kSecAttrAccount as String: "API key"
    ]

    static func loadKeyFile(at url: URL) throws -> String? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let raw = try String(contentsOf: url, encoding: .utf8)
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    static func saveKeyFile(_ value: String, to url: URL) throws {
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let tmp = dir.appendingPathComponent(".soniox.key.\(UUID().uuidString)")
        let fd = Darwin.open(tmp.path, O_WRONLY | O_CREAT | O_EXCL | O_TRUNC, S_IRUSR | S_IWUSR)
        guard fd >= 0 else { throw Problem("Cannot save Soniox API key.") }
        var moved = false
        defer {
            Darwin.close(fd)
            if !moved { unlink(tmp.path) }
        }
        let bytes = Array(value.utf8)
        let written = bytes.withUnsafeBytes { raw -> Int in
            guard let base = raw.baseAddress else { return 0 }
            var offset = 0
            while offset < raw.count {
                let n = Darwin.write(fd, base.advanced(by: offset), raw.count - offset)
                if n <= 0 { return -1 }
                offset += n
            }
            return offset
        }
        guard written == bytes.count, Darwin.fchmod(fd, S_IRUSR | S_IWUSR) == 0,
              Darwin.rename(tmp.path, url.path) == 0 else {
            throw Problem("Cannot save Soniox API key.")
        }
        moved = true
    }

    static func deleteKeyFile(at url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try FileManager.default.removeItem(at: url)
    }

    static func key() throws -> String {
        if let stored = try loadKeyFile(at: keyFile) { return stored }
        // One-time migration from legacy macOS Login Keychain (which re-prompts
        // for password on every launch of an ad-hoc-signed helper binary).
        var query = legacyItem
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return "" }
        if status == errSecUserCanceled || status == errSecAuthFailed {
            throw Problem("Keychain prompt cancelled. Paste your Soniox API key once in Settings.")
        }
        guard status == errSecSuccess, let data = result as? Data,
              let value = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty else {
            throw Problem("Cannot read Soniox key. Paste it once in Settings.")
        }
        try saveKeyFile(value, to: keyFile)
        _ = SecItemDelete(legacyItem as CFDictionary)
        return value
    }

    private static func save(_ value: String) throws {
        try saveKeyFile(value, to: keyFile)
        _ = SecItemDelete(legacyItem as CFDictionary)
    }

    private static func deleteKey() throws {
        try deleteKeyFile(at: keyFile)
        _ = SecItemDelete(legacyItem as CFDictionary)
    }

    struct SettingsReply: Encodable {
        let model: String
        let pause_media: Bool
    }

    @MainActor
    static func settings(current: String, pauseMedia: Bool = false) throws -> String? {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let menu = NSMenu()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        menu.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = edit
        app.mainMenu = menu
        app.finishLaunching()
        app.activate(ignoringOtherApps: true)
        let dialog = NSAlert()
        dialog.messageText = "Transcription settings"
        dialog.informativeText = "Offline keeps audio on this Mac. Soniox streams audio live while you speak. Internet and API credits are required."
        dialog.addButton(withTitle: "Save")
        dialog.addButton(withTitle: "Cancel")
        let panel = NSView(frame: NSRect(x: 0, y: 0, width: 340, height: 204))
        func label(_ title: String, _ y: CGFloat) {
            let field = NSTextField(labelWithString: title)
            field.frame = NSRect(x: 0, y: y, width: 340, height: 18)
            panel.addSubview(field)
        }
        label("Dictation model", 186)
        let model = NSPopUpButton(frame: NSRect(x: -2, y: 153, width: 344, height: 28))
        model.addItems(withTitles: ["Offline · TinyASR", "Soniox · stt-rt-v6", "Soniox · stt-rt-v5 (deprecated)"])
        model.selectItem(at: models.firstIndex(of: current) ?? 0)
        panel.addSubview(model)
        let pauseToggle = NSButton(checkboxWithTitle: "Pause media while dictating", target: nil, action: nil)
        pauseToggle.frame = NSRect(x: 0, y: 122, width: 340, height: 22)
        pauseToggle.state = pauseMedia ? .on : .off
        panel.addSubview(pauseToggle)
        let pauseHint = NSTextField(labelWithString: "Pauses playing audio or video and resumes when done.")
        pauseHint.frame = NSRect(x: 18, y: 103, width: 322, height: 16)
        pauseHint.font = .systemFont(ofSize: 11)
        pauseHint.textColor = .secondaryLabelColor
        panel.addSubview(pauseHint)
        label("Soniox API key · stored privately on this Mac", 76)
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 44, width: 340, height: 26))
        field.placeholderString = "Paste a key or leave blank to keep existing"
        panel.addSubview(field)
        let remove = NSButton(checkboxWithTitle: "Delete saved key", target: nil, action: nil)
        remove.frame = NSRect(x: 0, y: 7, width: 320, height: 22)
        panel.addSubview(remove)
        dialog.accessoryView = panel
        dialog.window.initialFirstResponder = field
        while dialog.runModal() == .alertFirstButtonReturn {
            let selected = models[model.indexOfSelectedItem]
            let value = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if remove.state == .on {
                guard selected == "offline", value.isEmpty else {
                    dialog.messageText = "Choose Offline and clear the field to delete."
                    continue
                }
                try deleteKey()
            } else if !value.isEmpty {
                guard value.utf8.allSatisfy({ (33...126).contains($0) }) else {
                    dialog.messageText = "Check the API key for invalid characters."
                    continue
                }
                try save(value)
            } else if selected != "offline", try key().isEmpty {
                dialog.messageText = "Enter a Soniox API key."
                continue
            }
            let encoded = try JSONEncoder().encode(SettingsReply(model: selected, pause_media: pauseToggle.state == .on))
            return String(decoding: encoded, as: UTF8.self)
        }
        return nil
    }

    struct Reply: Decodable {
        struct Token: Decodable { let text: String; let is_final: Bool }
        let tokens: [Token]?
        let error_code: Int?
        let finished: Bool?

        func checkError() throws {
            guard let error_code else { return }
            switch error_code {
            case 401, 403: throw Problem("Check your Soniox API key.")
            case 429: throw Problem("Soniox limit reached. Check credits.")
            default: throw Problem("Soniox error \(error_code). Check model and account.")
            }
        }
    }

    struct Transcript {
        private var committed = ""
        private var draft = ""

        mutating func apply(_ reply: Reply) throws -> String {
            try reply.checkError()
            var nextDraft = ""
            for token in reply.tokens ?? [] where token.text != "<end>" && token.text != "<fin>" {
                if token.is_final {
                    committed += token.text
                } else {
                    nextDraft += token.text
                }
            }
            draft = nextDraft
            return preview
        }

        var preview: String {
            let full = (committed + draft).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !full.isEmpty else { return "" }
            let words = full.split(whereSeparator: \.isWhitespace)
            if words.count <= 16 { return full }
            return words.suffix(16).joined(separator: " ")
        }

        var finalText: String {
            committed.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    static func languageHints(for language: String) -> [String] {
        language == "en" ? ["en"] : ["bn", "en"]
    }

    final class Stream {
        private static let chunkSize = 3_200 // 100 ms of 16 kHz mono Int16 PCM
        private let session: URLSession
        private let socket: URLSessionWebSocketTask
        private let audio: AsyncStream<Data>.Continuation
        private let sender: Task<Void, Never>
        private let receiver: Task<String, Error>
        private var finished = false

        init(
            model: String,
            language: String,
            key: String,
            onCaption: @escaping @MainActor (String) -> Void,
            onFailure: @escaping @Sendable (Error) -> Void
        ) throws {
            var request = URLRequest(url: URL(string: "wss://stt-rt.soniox.com/transcribe-websocket")!)
            request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
            let config: [String: Any] = [
                "model": model,
                "audio_format": "pcm_s16le",
                "sample_rate": 16_000,
                "num_channels": 1,
                "language_hints": Soniox.languageHints(for: language),
            ]
            let start = try JSONSerialization.data(withJSONObject: config)
            let startMessage = String(decoding: start, as: UTF8.self)

            let session = URLSession(configuration: .ephemeral)
            let socket = session.webSocketTask(with: request)
            let (chunks, continuation) = AsyncStream<Data>.makeStream()

            self.session = session
            self.socket = socket
            self.audio = continuation

            socket.resume()

            self.sender = Task {
                let connectTimeout = Task { [socket] in
                    try await Task.sleep(for: .seconds(8))
                    socket.cancel()
                }
                do {
                    try await socket.send(.string(startMessage))
                    connectTimeout.cancel()
                    var buffer = Data()
                    buffer.reserveCapacity(Stream.chunkSize * 2)
                    for await chunk in chunks {
                        try Task.checkCancellation()
                        buffer.append(chunk)
                        while buffer.count >= Stream.chunkSize {
                            let slice = Data(buffer.prefix(Stream.chunkSize))
                            buffer.removeFirst(Stream.chunkSize)
                            try await socket.send(.data(slice))
                        }
                    }
                    try Task.checkCancellation()
                    if !buffer.isEmpty {
                        try await socket.send(.data(buffer))
                    }
                    try await socket.send(.string(""))
                } catch {
                    connectTimeout.cancel()
                    socket.cancel()
                }
            }

            self.receiver = Task {
                defer { session.invalidateAndCancel() }
                var transcript = Transcript()
                var lastPreview = ""
                do {
                    while true {
                        try Task.checkCancellation()
                        let data: Data
                        switch try await socket.receive() {
                        case .string(let string): data = Data(string.utf8)
                        case .data(let bytes): data = bytes
                        @unknown default: throw Problem("Unexpected Soniox response.")
                        }
                        let reply = try JSONDecoder().decode(Reply.self, from: data)
                        let preview = try transcript.apply(reply)
                        if preview != lastPreview && !preview.isEmpty && !Task.isCancelled {
                            lastPreview = preview
                            await onCaption(preview)
                        }
                        if reply.finished == true {
                            return transcript.finalText
                        }
                    }
                } catch let error as Problem {
                    if !Task.isCancelled { onFailure(error) }
                    throw error
                } catch {
                    if Task.isCancelled { throw CancellationError() }
                    let problem = Problem("Soniox failed. Check connection and API key.")
                    onFailure(problem)
                    throw problem
                }
            }
        }

        // Thread-safe: AsyncStream.Continuation.yield is a safe no-op after finish().
        func push(_ pcm: Data) {
            guard !pcm.isEmpty else { return }
            audio.yield(pcm)
        }

        func finish() async throws -> String {
            guard !finished else { return try await receiver.value }
            finished = true
            audio.finish()
            let timeout = Task { [socket] in
                try await Task.sleep(for: .seconds(15))
                socket.cancel()
            }
            defer {
                timeout.cancel()
                sender.cancel()
            }
            return try await receiver.value
        }

        func cancel() {
            finished = true
            audio.finish()
            sender.cancel()
            receiver.cancel()
            socket.cancel()
            session.invalidateAndCancel()
        }
    }
}
