import Foundation

/// What separates an installed copy from Debug and fresh-install builds on the same Mac.
///
/// Every value comes from Info.plist. A build without them stops here instead of falling back to the
/// names, and therefore the private data, of the installed app.
enum AppIdentity {
    static let bundleIdentifier = value(for: "CFBundleIdentifier")
    static let supportDirectoryName = value(for: "AlphaApplicationSupportDirectory")
    static let keychainService = value(for: "AlphaKeychainService")

    static func supportFile(_ name: String) -> URL {
        applicationSupport
            .appendingPathComponent(supportDirectoryName, isDirectory: true)
            .appendingPathComponent(name)
    }

    static var applicationSupport: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    }

    private static func value(for key: String) -> String {
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String, !value.isEmpty else {
            preconditionFailure("Info.plist has no \(key)")
        }
        return value
    }
}
