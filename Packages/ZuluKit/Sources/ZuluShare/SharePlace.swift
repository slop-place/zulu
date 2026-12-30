import Foundation

/// A conversation something can be shared to. The raw value names it in the directory file
/// and in the share sheet's suggestions, so both outlive the process that wrote them.
public enum SharePlace: Hashable, Sendable {
    case topic(channelID: Int, name: String)
    /// Everyone in the conversation, the viewer included, sorted.
    case direct(userIDs: [Int])
}

extension SharePlace: RawRepresentable, Codable {
    private static let topicPrefix = "c:"
    private static let directPrefix = "d:"

    public init?(rawValue: String) {
        if rawValue.hasPrefix(Self.topicPrefix) {
            let parts = rawValue.dropFirst(Self.topicPrefix.count)
                .split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2, let channelID = Int(parts[0]) else { return nil }
            self = .topic(channelID: channelID, name: String(parts[1]))
        } else if rawValue.hasPrefix(Self.directPrefix) {
            let userIDs = rawValue.dropFirst(Self.directPrefix.count).split(separator: ",").compactMap { Int($0) }
            guard !userIDs.isEmpty else { return nil }
            self = .direct(userIDs: userIDs)
        } else {
            return nil
        }
    }

    public var rawValue: String {
        switch self {
        case .topic(let channelID, let name): "\(Self.topicPrefix)\(channelID)/\(name)"
        case .direct(let userIDs): Self.directPrefix + userIDs.map(String.init).joined(separator: ",")
        }
    }
}
