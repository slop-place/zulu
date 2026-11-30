import Foundation
import SwiftUI
import ZuluStore

/// Whether Recent is offered at all. Off, it leaves the tab bar, the rail and the menus.
enum RecentSettings {
    static let showsKey = "sidebar.showsRecent"
}

/// One row of the Recent list, resolved against the model: where it opens, what it is
/// called, and who last spoke. A chat channel's rows are merged by `resolve`, which is
/// why the counts are writable.
struct RecentEntry: Identifiable, Equatable {
    let id: String
    let destination: AppModel.Destination
    let title: String
    /// The channel a topic lives in, given its own line so the preview is not cut to make room.
    let channel: String?
    let preview: String?
    let date: Date?
    let isRestricted: Bool
    let avatarName: String
    let avatarUserID: Int?
    var unreadCount: Int
    var mentionCount: Int
    /// The conversation whose newest message this row is waiting on, if any.
    let missingNewest: ConversationSource?

    /// A direct message drawn exactly as Recent draws one, so the two lists match.
    @MainActor
    init(dm: DMSummary, model: AppModel) {
        id = dm.dmKey
        destination = .dm(dm.dmKey)
        title = model.title(forDM: dm.dmKey)
        channel = nil
        preview = model.preview(forDM: dm)
        date = dm.date
        isRestricted = false
        avatarName = title
        avatarUserID = model.soleParticipant(inDM: dm.dmKey)
        unreadCount = dm.unreadCount
        mentionCount = 0
        missingNewest = dm.date == nil ? .dm(key: dm.dmKey) : nil
    }

    @MainActor
    init(row: RecentConversation, model: AppModel) {
        id = row.id
        date = row.date
        missingNewest = row.lastTimestamp != nil ? nil : row.dmKey.map { .dm(key: $0) }
            ?? .topic(channelID: row.channelID ?? 0, name: row.topic ?? "", channelName: row.channelName ?? "")
        isRestricted = row.isRestricted ?? false
        unreadCount = row.unreadCount
        mentionCount = row.mentionCount
        let lastMessage = model.preview(for: row)

        if let dmKey = row.dmKey {
            destination = .dm(dmKey)
            title = model.title(forDM: dmKey)
            channel = nil
            preview = lastMessage
            avatarName = title
            avatarUserID = model.soleParticipant(inDM: dmKey)
        } else {
            let channelID = row.channelID ?? 0
            let channelName = row.channelName ?? ""
            let topic = row.topic ?? ""
            if row.isForum == true {
                // The topic is the name; the channel is where it lives, said underneath
                // so the name has the whole line.
                destination = .topic(channelID: channelID, name: topic, channelName: channelName)
                title = topic.isEmpty ? "general chat" : topic
                channel = "#\(channelName)"
                preview = lastMessage
            } else {
                destination = .channel(channelID)
                title = "#\(channelName)"
                channel = nil
                preview = lastMessage
            }
            avatarName = row.lastSender ?? channelName
            avatarUserID = row.lastSenderID
        }
    }

    /// A chat channel is one conversation however many topics the server files it
    /// under, so its topics fold into one row that opens the channel itself.
    @MainActor
    static func resolve(_ rows: [RecentConversation], model: AppModel) -> [RecentEntry] {
        var entries: [RecentEntry] = []
        var chatChannelRows: [Int: Int] = [:]
        for row in rows {
            if row.isDirect || row.isForum == true {
                entries.append(RecentEntry(row: row, model: model))
            } else if let channelID = row.channelID {
                if let index = chatChannelRows[channelID] {
                    entries[index].unreadCount += row.unreadCount
                    entries[index].mentionCount += row.mentionCount
                } else {
                    chatChannelRows[channelID] = entries.count
                    entries.append(RecentEntry(row: row, model: model))
                }
            }
        }
        return entries
    }

}

extension AppModel {
    func markRead(_ entry: RecentEntry) async {
        switch entry.destination {
        case .dm(let key):
            await markConversationRead(.dm(key: key))
        case .topic(let channelID, let name, let channelName):
            await markConversationRead(.topic(channelID: channelID, name: name, channelName: channelName))
        case .channel(let id):
            await markChannelRead(id)
        }
    }
}

/// How a conversation list dates things: the time today, the day this week, the date
/// otherwise. The year only when it is not this one.
enum RecentTime {
    static func label(for date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) {
            return date.formatted(date: .omitted, time: .shortened)
        }
        if calendar.isDateInYesterday(date) {
            return "Yesterday"
        }
        if let weekAgo = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: now)), date >= weekAgo {
            return date.formatted(.dateTime.weekday(.abbreviated))
        }
        if calendar.isDate(date, equalTo: now, toGranularity: .year) {
            return date.formatted(.dateTime.month(.abbreviated).day())
        }
        return date.formatted(.dateTime.year().month(.abbreviated).day())
    }
}

/// Where a recent conversation lives, with the lock for a private channel. Draws nothing
/// for a direct message or a chat channel, whose title already says where it is.
struct RecentChannelLine: View {
    let channel: String?
    let isRestricted: Bool

    var body: some View {
        if let channel {
            HStack(spacing: 3) {
                Text(channel).lineLimit(1)
                if isRestricted {
                    Image(systemName: "lock.fill").imageScale(.small)
                }
            }
            .fontWeight(.medium)
            .foregroundStyle(TextTone.secondary)
        }
    }
}

/// When a conversation last moved: in the accent colour while it has something unread,
/// otherwise as quiet as the preview beside it.
struct ConversationTime: View {
    let date: Date
    let isUnread: Bool

    var body: some View {
        Text(RecentTime.label(for: date))
            .fontWeight(isUnread ? .semibold : .regular)
            .foregroundStyle(isUnread ? Color.accentColor : TextTone.tertiary)
            .monospacedDigit()
            .fixedSize()
    }
}
