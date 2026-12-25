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
        XCTAssertEqual(TranscriptionHistoryStore(fileURL: url).entries.map(\.text), ["New dictation"])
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
