import Foundation

/// One JSON document on disk that is never overwritten after a failed read.
///
/// Both stores keep their whole document in memory and rewrite it on each change. Without this rule a
/// single unreadable byte would show up as an empty history, and the next dictation would replace
/// everything the user had.
@MainActor
final class JSONFileStore<Document: Codable> {
    let fileURL: URL
    private var canOverwrite = true

    init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// Returns nil when nothing was saved yet or the document could not be read.
    func load() -> Document? {
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        } catch {
            // The document exists but is out of reach, so this run keeps its changes in memory only.
            canOverwrite = false
            log("Could not read", error)
            return nil
        }
        do {
            return try JSONDecoder.storage.decode(Document.self, from: data)
        } catch {
            log("Could not decode", error)
            setUnreadableFileAside()
            return nil
        }
    }

    func save(_ document: Document) {
        guard canOverwrite else { return }
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try JSONEncoder.storage.encode(document).write(to: fileURL, options: .atomic)
        } catch {
            log("Could not save", error)
        }
    }

    /// Deleting all data must include the copies set aside by earlier failed reads.
    func removeUnreadableFiles() {
        for url in unreadableFiles { try? FileManager.default.removeItem(at: url) }
        canOverwrite = true
    }

    var unreadableFiles: [URL] {
        let siblings = try? FileManager.default.contentsOfDirectory(
            at: fileURL.deletingLastPathComponent(), includingPropertiesForKeys: nil
        )
        return (siblings ?? []).filter { $0.lastPathComponent.hasPrefix(unreadablePrefix) }
    }

    private var unreadablePrefix: String {
        fileURL.deletingPathExtension().lastPathComponent + ".unreadable-"
    }

    private func setUnreadableFileAside() {
        let copy = fileURL.deletingLastPathComponent()
            .appendingPathComponent("\(unreadablePrefix)\(UUID().uuidString).json")
        do {
            try FileManager.default.moveItem(at: fileURL, to: copy)
        } catch {
            canOverwrite = false
            log("Could not set aside", error)
        }
    }

    private func log(_ action: String, _ error: any Error) {
        let name = fileURL.lastPathComponent
        Log.app.error(
            "\(action, privacy: .public) \(name, privacy: .public): \(error.localizedDescription, privacy: .public)")
    }
}

extension JSONEncoder {
    /// Readable, stable output: users can inspect exactly what is stored about them.
    static var storage: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return encoder
    }
}

extension JSONDecoder {
    static var storage: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
