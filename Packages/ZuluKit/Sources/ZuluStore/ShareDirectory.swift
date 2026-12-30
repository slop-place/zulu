import Foundation
import GRDB
import ZuluShare

extension ZuluStore {
    private static let sharedRecentsLimit = 30
    private static let sharedTopicsPerChannel = 100

    public func shareDirectory(for account: ShareDirectory.Account) throws -> ShareDirectory {
        try writer.read { db in
            let topics = Dictionary(
                grouping: try TopicRecord.order(Column("maxMessageID").desc).fetchAll(db), by: \.channelID
            )
            return ShareDirectory(
                account: account,
                recents: try RecentConversation.newest(Self.sharedRecentsLimit, in: db).map(\.sharePlace),
                channels: try ChannelSummary.visible(in: db).map { channel in
                    ShareDirectory.Channel(
                        id: channel.id,
                        name: channel.name,
                        isRestricted: channel.isRestricted,
                        isForum: channel.rendersAsForum,
                        topics: (topics[channel.id] ?? []).prefix(Self.sharedTopicsPerChannel).map(\.name),
                        generalTopic: channel.generalChatName
                    )
                },
                people: try UserRecord.order(Column("isBot"), Column("fullName").collating(.nocase)).fetchAll(db).map {
                    ShareDirectory.Person(id: $0.id, name: $0.fullName, email: $0.email, avatarURL: $0.avatarURL)
                }
            )
        }
    }
}

private extension RecentConversation {
    var sharePlace: SharePlace {
        if let dmKey { return .direct(userIDs: dmKey.split(separator: ",").compactMap { Int($0) }) }
        return .topic(channelID: channelID ?? 0, name: topic ?? "")
    }
}
