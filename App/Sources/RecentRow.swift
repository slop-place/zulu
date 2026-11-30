import SwiftUI

/// One conversation in the drawer's Recent list: who spoke last, what they said, and
/// when. Sized like a direct message row, since most of what moves is people talking.
///
/// Unread has to be told apart at a glance in a list where everything moved lately, so it
/// is marked three ways, as Messages and Mail do: a dot before the row, a count after it,
/// and the time in the accent colour. Read rows keep readable text and quiet the avatar.
struct RecentRow: View, Equatable {
    let entry: RecentEntry
    let isOpen: Bool
    let minHeight: CGFloat
    @Environment(\.displayScale) private var displayScale

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.entry == rhs.entry && lhs.isOpen == rhs.isOpen && lhs.minHeight == rhs.minHeight
    }

    private var isUnread: Bool { entry.unreadCount > 0 }

    private static let leadingPadding: CGFloat = 4
    private static let avatarSize: CGFloat = 34
    private static let avatarSpacing: CGFloat = 9
    private static let previewLinesWithoutChannel = 2
    /// Where the text starts, past the unread dot and the avatar.
    private static let separatorInset = leadingPadding + ConversationUnreadDot.size
        + ConversationUnreadDot.spacing + avatarSize + avatarSpacing

    var body: some View {
        HStack(spacing: ConversationUnreadDot.spacing) {
            ConversationUnreadDot(visible: isUnread)
            HStack(spacing: Self.avatarSpacing) {
                SenderAvatar(name: entry.avatarName, userID: entry.avatarUserID, size: Self.avatarSize)
                    .opacity(isUnread ? 1 : 0.8)
                    // An initial read out before the name says nothing.
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(entry.title)
                            .font(.callout.weight(isUnread ? .semibold : .medium))
                            .foregroundStyle(isUnread ? SidebarTone.unread : SidebarTone.readTitle)
                            .lineLimit(1)
                        if entry.channel == nil, entry.isRestricted {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(TextTone.tertiary)
                        }
                        Spacer(minLength: 4)
                        if let date = entry.date {
                            Text(RecentTime.label(for: date))
                                .font(.caption.weight(isUnread ? .semibold : .regular))
                                .foregroundStyle(isUnread ? Color.accentColor : TextTone.tertiary)
                                .monospacedDigit()
                                .fixedSize()
                        }
                    }
                    RecentChannelLine(channel: entry.channel, isRestricted: entry.isRestricted)
                        .font(.footnote)
                    HStack(alignment: .top, spacing: 4) {
                        // Without a channel line, the preview takes its room.
                        Text(entry.preview ?? " ")
                            .font(.footnote)
                            .foregroundStyle(isUnread ? TextTone.secondary : TextTone.tertiary)
                            .lineLimit(entry.channel == nil ? Self.previewLinesWithoutChannel : 1)
                        Spacer(minLength: 4)
                        if entry.mentionCount > 0 {
                            Badge(count: entry.mentionCount, mention: true)
                        } else if isUnread {
                            UnreadCount(count: entry.unreadCount)
                        }
                    }
                }
            }
        }
        .frame(minHeight: minHeight)
        .padding(.leading, Self.leadingPadding)
        .padding(.trailing, 8)
        .padding(.vertical, 6)
        .background(
            isOpen ? Color(.tertiarySystemFill) : .clear,
            in: RoundedRectangle(cornerRadius: 8)
        )
        .overlay(alignment: .bottom) {
            // Inset to the text, as Messages and Mail draw it, so avatars stand in a column.
            Rectangle()
                .fill(.separator)
                .frame(height: 1 / displayScale)
                .padding(.leading, Self.separatorInset)
                .opacity(isOpen ? 0 : 1)
        }
        .contentShape(.rect)
        .accessibilityValue(isUnread ? "\(entry.unreadCount) unread" : "")
    }
}

/// The accent dot before an unread conversation in the drawer's lists. Its slot is always
/// there, so read and unread rows line up.
struct ConversationUnreadDot: View {
    let visible: Bool

    static let size: CGFloat = 8
    static let spacing: CGFloat = 6

    var body: some View {
        Circle()
            .fill(Color.accentColor)
            .frame(width: Self.size, height: Self.size)
            .opacity(visible ? 1 : 0)
    }
}
