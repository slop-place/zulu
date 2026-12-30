import Foundation

/// The App Group the app and its share extension both open.
public enum ShareContainer {
    /// Also a keychain access group, which is how the extension reads the API key.
    public static let groupID = "group.com.bwees.zulu"
    private static let filename = "share-directory.json"

    /// Takes an encoded `ShareDirectory`, so that a large one is encoded off the main actor.
    public static func write(_ directory: Data) throws {
        guard let url = fileURL else { throw CocoaError(.fileNoSuchFile) }
        try directory.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    public static func read() -> ShareDirectory? {
        fileURL.flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode(ShareDirectory.self, from: $0) }
    }

    public static func clear() {
        guard let fileURL else { return }
        try? FileManager.default.removeItem(at: fileURL)
    }

    private static var fileURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID)?
            .appending(path: filename, directoryHint: .notDirectory)
    }
}
