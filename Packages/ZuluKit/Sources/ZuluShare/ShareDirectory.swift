import Foundation
import ZuluEmoji

/// Everywhere the signed-in account can share to. The app writes it for the share
/// extension, which has no store of its own.
public struct ShareDirectory: Codable, Equatable, Sendable {
    public struct Account: Codable, Equatable, Sendable {
        public let realmURL: URL
        public let email: String
        public let userID: Int

        public init(realmURL: URL, email: String, userID: Int) {
            self.realmURL = realmURL
            self.email = email
            self.userID = userID
        }
    }

    public struct Channel: Codable, Equatable, Hashable, Sendable, Identifiable {
        public let id: Int
        public let name: String
        public let isRestricted: Bool
        public let isForum: Bool
        /// Newest first.
        public let topics: [String]
        public let generalTopic: String

        public init(
            id: Int, name: String, isRestricted: Bool, isForum: Bool, topics: [String], generalTopic: String
        ) {
            self.id = id
            self.name = name
            self.isRestricted = isRestricted
            self.isForum = isForum
            self.topics = topics
            self.generalTopic = generalTopic
        }

        /// Where a chat channel's traffic is, which is the topic the app opens it on.
        public var chatPlace: SharePlace { .topic(channelID: id, name: topics.first ?? generalTopic) }
    }

    public struct Person: Codable, Equatable, Sendable, Identifiable {
        public let id: Int
        public let name: String
        public let email: String?
        public let avatarURL: String?

        public init(id: Int, name: String, email: String?, avatarURL: String?) {
            self.id = id
            self.name = name
            self.email = email
            self.avatarURL = avatarURL
        }
    }

    public let account: Account
    /// Newest first.
    public let recents: [SharePlace]
    /// In sidebar order.
    public let channels: [Channel]
    public let people: [Person]

    public init(account: Account, recents: [SharePlace], channels: [Channel], people: [Person]) {
        self.account = account
        self.recents = recents
        self.channels = channels
        self.people = people
    }
}

/// A place with the names a person knows it by.
public struct ShareTarget: Hashable, Sendable, Identifiable {
    public let place: SharePlace
    public let title: String
    public let subtitle: String?
    /// Set for a conversation with one person, whose picture stands for it.
    public let avatarURL: String?

    public init(place: SharePlace, title: String, subtitle: String?, avatarURL: String?) {
        self.place = place
        self.title = title
        self.subtitle = subtitle
        self.avatarURL = avatarURL
    }

    public var id: String { place.rawValue }
}

/// The directory made ready to look things up in.
public struct ShareIndex: Sendable {
    public struct Results: Equatable, Sendable {
        public let conversations: [ShareTarget]
        public let channels: [ShareDirectory.Channel]
        public let people: [ShareTarget]

        public var isEmpty: Bool { conversations.isEmpty && channels.isEmpty && people.isEmpty }
    }

    private static let unnamedTopic = "general chat"
    private static let notesToSelf = "Notes to self"
    private static let wordSeparator: Character = " "

    public let directory: ShareDirectory
    private let channels: [Int: ShareDirectory.Channel]
    private let people: [Int: ShareDirectory.Person]

    public init(_ directory: ShareDirectory) {
        self.directory = directory
        channels = Dictionary(directory.channels.map { ($0.id, $0) }) { first, _ in first }
        people = Dictionary(directory.people.map { ($0.id, $0) }) { first, _ in first }
    }

    /// Nil when the place is one this account can no longer see, or holds a person the
    /// directory cannot name: nobody should receive a share unannounced.
    public func target(for place: SharePlace) -> ShareTarget? {
        switch place {
        case .topic(let channelID, let name):
            guard let channel = channels[channelID] else { return nil }
            if !channel.isForum {
                return ShareTarget(place: channel.chatPlace, title: "#\(channel.name)", subtitle: nil, avatarURL: nil)
            }
            let title = name.isEmpty ? Self.unnamedTopic : name
            return ShareTarget(place: place, title: title, subtitle: "#\(channel.name)", avatarURL: nil)
        case .direct(let userIDs):
            let otherIDs = userIDs.filter { $0 != directory.account.userID }
            if otherIDs.isEmpty {
                return ShareTarget(place: place, title: Self.notesToSelf, subtitle: nil, avatarURL: nil)
            }
            let others = otherIDs.compactMap { people[$0] }
            guard others.count == otherIDs.count else { return nil }
            return ShareTarget(
                place: place,
                title: others.map(\.name).sorted().joined(separator: ", "),
                subtitle: nil,
                avatarURL: others.count == 1 ? others[0].avatarURL : nil
            )
        }
    }

    /// Nothing typed gives the recent conversations and every channel. People are too many
    /// to list, so they only answer a search.
    public func results(for query: String) -> Results {
        let recents = conversations(directory.recents)
        guard let search = Search(query) else {
            return Results(conversations: recents, channels: directory.channels, people: [])
        }
        let recentPlaces = Set(recents.map(\.place))
        let olderTopics = directory.channels.filter(\.isForum).flatMap { channel in
            channel.topics.map { SharePlace.topic(channelID: channel.id, name: $0) }
        }.filter { !recentPlaces.contains($0) }
        return Results(
            conversations: search.ranked(recents + conversations(olderTopics), by: \.title),
            channels: search.ranked(directory.channels, by: \.name),
            people: search.ranked(
                directory.people.map(target(for:)).filter { !recentPlaces.contains($0.place) }, by: \.title
            )
        )
    }

    public func topics(in channel: ShareDirectory.Channel, matching query: String) -> [ShareTarget] {
        let all = conversations(channel.topics.map { .topic(channelID: channel.id, name: $0) })
        return Search(query)?.ranked(all, by: \.title) ?? all
    }

    /// A chat channel is one conversation however many topics it has.
    private func conversations(_ places: [SharePlace]) -> [ShareTarget] {
        var chatChannels = Set<Int>()
        return places.compactMap { place in
            if case .topic(let channelID, _) = place, channels[channelID]?.isForum == false,
               !chatChannels.insert(channelID).inserted {
                return nil
            }
            return target(for: place)
        }
    }

    private func target(for person: ShareDirectory.Person) -> ShareTarget {
        let place = SharePlace.direct(userIDs: Set([person.id, directory.account.userID]).sorted())
        return ShareTarget(place: place, title: person.name, subtitle: person.email, avatarURL: person.avatarURL)
    }

    private struct Search {
        private static let buckets = MatchQuality.other.rawValue + 1
        private let query: String
        private let words: [Substring]

        init?(_ text: String) {
            query = MatchText.normalized(text.trimmingCharacters(in: .whitespaces))
            guard !query.isEmpty else { return nil }
            words = MatchText.words(query)
        }

        func ranked<Element>(_ items: [Element], by name: (Element) -> String) -> [Element] {
            Ranked.sorted(
                items.compactMap { item in
                    MatchText.quality(
                        query: query, queryWords: words, name: MatchText.normalized(name(item)),
                        looseSeparator: ShareIndex.wordSeparator
                    ).map { (item, $0.rawValue) }
                },
                buckets: Self.buckets
            )
        }
    }
}
