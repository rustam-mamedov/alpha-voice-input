import XCTest

@testable import AlphaVoiceInput

@MainActor
final class StorageTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("storage-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testTranscriptionHistoryPersistsEditsAndDeletes() throws {
        let fileURL = directory.appendingPathComponent("transcriptions.json")

        let store = TranscriptionHistoryStore(fileURL: fileURL)
        let first = try XCTUnwrap(
            store.add(
                text: "Обнови README",
                languages: ["ru", "en", "ru"],
                sourceApplication: "iTerm2",
                recordingDuration: 4.2
            ))
        let second = try XCTUnwrap(store.add(text: "Second message"))

        XCTAssertEqual(store.entries.map(\.id), [second.id, first.id])
        XCTAssertEqual(store.entries.last?.languages, ["en", "ru"])

        store.update(id: first.id, text: "Обнови README и CHANGELOG")
        let reloaded = TranscriptionHistoryStore(fileURL: fileURL)
        XCTAssertEqual(reloaded.entries.first?.id, second.id)
        XCTAssertEqual(reloaded.entries.last?.text, "Обнови README и CHANGELOG")
        XCTAssertNotNil(reloaded.entries.last?.updatedAt)

        reloaded.delete(id: second.id)
        XCTAssertEqual(reloaded.entries.map(\.id), [first.id])
    }

    func testUsageAnalyticsPersistsWithoutDictatedText() throws {
        let fileURL = directory.appendingPathComponent("usage-analytics.json")

        let historyEntry = TranscriptionEntry(
            text: "PRIVATE DICTATED CONTENT MUST NEVER BE EXPORTED",
            languages: ["en"],
            sourceApplication: "Terminal",
            sourceBundleIdentifier: "com.apple.Terminal",
            recordingDuration: 4.5
        )
        let store = UsageAnalyticsStore(fileURL: fileURL)
        store.backfill(from: [historyEntry])
        store.backfill(from: [historyEntry])
        store.recordInteraction(.historyOpened)

        XCTAssertEqual(store.sessions.count, 1)
        XCTAssertEqual(store.sessions.first?.characterCount, historyEntry.text.count)
        XCTAssertEqual(store.sessions.first?.wordCount, 7)

        let export = String(decoding: try store.exportData(), as: UTF8.self)
        XCTAssertFalse(export.contains(historyEntry.text))
        XCTAssertTrue(export.contains("com.apple.Terminal"))

        let reloaded = UsageAnalyticsStore(fileURL: fileURL)
        XCTAssertEqual(reloaded.sessions.map(\.id), store.sessions.map(\.id))
        XCTAssertEqual(reloaded.sessions.map(\.outcome), store.sessions.map(\.outcome))
        XCTAssertEqual(reloaded.sessions.map(\.characterCount), store.sessions.map(\.characterCount))
        XCTAssertEqual(reloaded.interactions.map(\.id), store.interactions.map(\.id))
        XCTAssertEqual(reloaded.interactions.map(\.kind), store.interactions.map(\.kind))
    }

    func testUsageAnalyticsRespectsOptOutAndClearDoesNotBackfillAgain() throws {
        let fileURL = directory.appendingPathComponent("usage-analytics.json")

        var enabled = false
        let store = UsageAnalyticsStore(fileURL: fileURL, isEnabled: { enabled })
        let session = UsageSessionRecord(
            startedAt: Date(),
            mode: .pushToTalk,
            outcome: .success,
            characterCount: 20,
            wordCount: 4
        )
        store.record(session)
        store.recordInteraction(.settingsOpened)
        XCTAssertTrue(store.sessions.isEmpty)
        XCTAssertTrue(store.interactions.isEmpty)

        enabled = true
        let historyEntry = TranscriptionEntry(text: "Backfill once")
        store.backfill(from: [historyEntry])
        XCTAssertEqual(store.sessions.count, 1)
        store.deleteAll()
        store.backfill(from: [historyEntry])
        XCTAssertTrue(store.sessions.isEmpty)
    }

    func testDamagedHistoryIsSetAsideInsteadOfOverwritten() throws {
        let url = directory.appendingPathComponent("transcriptions.json")
        let damaged = Data(#"[{"id":"broken"#.utf8)
        try damaged.write(to: url)

        let store = TranscriptionHistoryStore(fileURL: url)
        XCTAssertTrue(store.entries.isEmpty)
        store.add(text: "New dictation")

        let copies = JSONFileStore<[TranscriptionEntry]>(fileURL: url).unreadableFiles
        XCTAssertEqual(copies.count, 1)
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(copies.first)), damaged)
        let reopened = TranscriptionHistoryStore(fileURL: url)
        XCTAssertEqual(reopened.entries.map(\.text), ["New dictation"])

        XCTAssertTrue(reopened.hasUnreadableFiles, "The history window keeps mentioning the damaged file")
        reopened.deleteAll()
        XCTAssertFalse(reopened.hasUnreadableFiles)
        XCTAssertFalse(FileManager.default.fileExists(atPath: try XCTUnwrap(copies.first).path))
    }

    func testFileThatCannotBeReadIsLeftAlone() throws {
        let url = directory.appendingPathComponent("transcriptions.json")
        let original = Data("[]".utf8)
        try original.write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: url.path)

        let store = TranscriptionHistoryStore(fileURL: url)
        store.add(text: "Kept in memory only")
        XCTAssertEqual(store.entries.count, 1)

        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        XCTAssertEqual(try Data(contentsOf: url), original)
    }

    func testDeletingAllHistoryAlsoDeletesDamagedCopies() throws {
        let url = directory.appendingPathComponent("transcriptions.json")
        try Data("not json".utf8).write(to: url)
        let store = TranscriptionHistoryStore(fileURL: url)
        store.add(text: "New dictation")

        store.deleteAll()

        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), ["transcriptions.json"])
        XCTAssertTrue(TranscriptionHistoryStore(fileURL: url).entries.isEmpty)
    }

    func testDamagedAnalyticsIsSetAside() throws {
        let url = directory.appendingPathComponent("usage-analytics.json")
        try Data("{}".utf8).write(to: url)
        let store = UsageAnalyticsStore(fileURL: url)
        store.recordInteraction(.settingsOpened)

        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path).count, 2)
        XCTAssertEqual(UsageAnalyticsStore(fileURL: url).interactions.map(\.kind), [.settingsOpened])
    }

    func testTestsRunUnderTheIsolatedDebugIdentity() {
        XCTAssertEqual(AppIdentity.supportDirectoryName, "Alpha Voice Input Debug")
        XCTAssertEqual(AppIdentity.keychainService, "com.local.OpenAIVoiceInput.debug")
    }
}
