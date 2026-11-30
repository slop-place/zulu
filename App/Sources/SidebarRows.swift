import SwiftUI

/// The measurements every row in the channel list shares, so channel names, topic names
/// and the thread between them line up. The dot and icon columns grow with Dynamic Type,
/// so the views that line up with them read their own scaled widths (`SidebarColumns`).
@MainActor
enum SidebarMetrics {
    /// The system's smallest comfortable tap target, for channel and topic rows alike.
    static let rowMinHeight: CGFloat = 44
    static let topicRowVerticalPadding: CGFloat = 8
    static let rowPadding: CGFloat = 8
    static let rowSpacing: CGFloat = 7
    static let iconSlotWidth: CGFloat = 22
    static let iconSize: CGFloat = 15
    /// Room above and below a channel name, which may wrap to a second line.
    static let channelRowVerticalPadding: CGFloat = 6
    static let channelLineLimit = 2
    static let topicLineLimit = 2
    static let rowCornerRadius: CGFloat = 10
    /// How far a selected topic's highlight reaches left of its name.
    static let topicHighlightLeadIn: CGFloat = 10

    static let threadWidth: CGFloat = 2
    /// Below a highlighted channel, the thread starts clear of the highlight.
    static let threadTopInset: CGFloat = 10
    /// Below a plain channel, the thread rises to just under its icon.
    static let threadTopInsetUnderIcon: CGFloat = -4
    static let threadBottomInset: CGFloat = 14
    /// Pulls a forum's first topic up toward the channel it hangs from.
    static let threadLeadIn: CGFloat = -4
    /// The gap cut out of the thread around an unread dot.
    static let dotRingWidth: CGFloat = 2
    /// Centres the unread dot on the first line's lowercase letters rather than its baseline.
    static let dotBaselineDrop: CGFloat = 3

    static let allTopicsChevronSpacing: CGFloat = 3
    static let separatorSpacing: CGFloat = 6
}

/// The scaled dot and icon columns, and where the thread and names fall from them.
/// Every row reads the same text style, so their columns agree at any size.
@MainActor
struct SidebarColumns: DynamicProperty {
    @ScaledMetric(relativeTo: .body) var dot = UnreadDot.size
    @ScaledMetric(relativeTo: .body) var iconSlot = SidebarMetrics.iconSlotWidth
    @ScaledMetric(relativeTo: .body) var icon = SidebarMetrics.iconSize
    @ScaledMetric(relativeTo: .body) var ring = SidebarMetrics.dotRingWidth
    @ScaledMetric(relativeTo: .body) var separatorSpacing = SidebarMetrics.separatorSpacing

    /// Where a name starts past the row's padding.
    var titleInset: CGFloat { dot + SidebarMetrics.rowSpacing + iconSlot + SidebarMetrics.rowSpacing }
    /// Where a topic row's dot column starts past the row's padding.
    var topicDotInset: CGFloat { dot + SidebarMetrics.rowSpacing }
    /// The middle of the icon column, where the thread runs.
    var threadCenter: CGFloat { SidebarMetrics.rowPadding + topicDotInset + iconSlot / 2 }
}

/// A channel, or a topic promoted to channel level: what it is, whether it is private or
/// pinned, and what is waiting in it.
struct ChannelRowLabel: View {
    let name: String
    var isForum = false
    /// A promoted topic: one conversation sitting among the channels.
    var isTopic = false
    var isRestricted = false
    var isPinned = false
    var unreadCount = 0
    var mentionCount = 0
    var isSelected = false

    @Environment(\.dynamicTypeSize) private var typeSize
    private let columns = SidebarColumns()

    private var isUnread: Bool { unreadCount > 0 }

    var body: some View {
        HStack(spacing: SidebarMetrics.rowSpacing) {
            UnreadDot(visible: isUnread, diameter: columns.dot)
            ChannelIcon(isForum: isForum, size: columns.icon, isTopic: isTopic)
                .foregroundStyle(isUnread || isSelected ? SidebarTone.unread : SidebarTone.readIcon)
                .frame(width: columns.iconSlot, alignment: .center)
            Text(name)
                .font(.body.weight(isUnread ? .semibold : .regular))
                .foregroundStyle(isUnread || isSelected ? SidebarTone.unread : SidebarTone.readTitle)
                .lineLimit(typeSize.isAccessibilitySize ? nil : SidebarMetrics.channelLineLimit)
            if isRestricted { LockMark() }
            Spacer(minLength: 4)
            if isPinned { PinMark() }
            Badge(count: mentionCount, mention: true)
                .fixedSize()
        }
        .padding(.horizontal, SidebarMetrics.rowPadding)
        .padding(.vertical, SidebarMetrics.channelRowVerticalPadding)
        .frame(minHeight: SidebarMetrics.rowMinHeight)
        .background(
            isSelected ? Color(.tertiarySystemFill) : .clear,
            in: RoundedRectangle(cornerRadius: SidebarMetrics.rowCornerRadius)
        )
        .contentShape(.rect)
    }
}

/// One topic hanging off its channel. Its unread mark sits on the thread, in the column
/// of the channel's icon; its highlight starts clear of the thread.
struct TopicRowLabel: View {
    let name: String
    var unreadCount = 0
    var isSelected = false

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .subheadline) private var dotBaselineDrop = SidebarMetrics.dotBaselineDrop
    private let columns = SidebarColumns()

    private var isUnread: Bool { unreadCount > 0 }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: SidebarMetrics.rowSpacing) {
            UnreadDot(visible: isUnread, diameter: columns.dot)
                // Cuts a gap out of the thread behind it, whatever the list is drawn on.
                .background {
                    if isUnread {
                        Circle().padding(-columns.ring).blendMode(.destinationOut)
                    }
                }
                .frame(width: columns.iconSlot)
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + dotBaselineDrop }
            Text(name.isEmpty ? "general chat" : name)
                .font(.subheadline.weight(isUnread ? .semibold : .regular))
                .foregroundStyle(isUnread || isSelected ? SidebarTone.unread : SidebarTone.readTopic)
                .lineLimit(typeSize.isAccessibilitySize ? nil : SidebarMetrics.topicLineLimit)
                .padding(.vertical, SidebarMetrics.topicRowVerticalPadding)
                .frame(maxWidth: .infinity, minHeight: SidebarMetrics.rowMinHeight, alignment: .leading)
                .padding(.leading, SidebarMetrics.topicHighlightLeadIn)
                .padding(.trailing, SidebarMetrics.rowPadding)
                .background(
                    isSelected ? Color(.tertiarySystemFill) : .clear,
                    in: RoundedRectangle(cornerRadius: SidebarMetrics.rowCornerRadius)
                )
                .padding(.leading, -SidebarMetrics.topicHighlightLeadIn)
        }
        .padding(.leading, SidebarMetrics.rowPadding + columns.topicDotInset)
        .contentShape(.rect)
    }
}

/// A forum channel's topics with the thread running down beside them, and the way to the
/// rest of them underneath.
struct TopicThread<Topics: View>: View {
    /// Whether the channel above is highlighted. The thread then starts clear of the
    /// highlight; otherwise it rises to just under the channel's icon.
    var isChannelSelected = false
    let showAll: () -> Void
    @ViewBuilder let topics: () -> Topics

    private let columns = SidebarColumns()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0, content: topics)
                .background(alignment: .topLeading) {
                    Capsule()
                        .fill(SidebarTone.thread)
                        .frame(width: SidebarMetrics.threadWidth)
                        .padding(
                            .top,
                            isChannelSelected ? SidebarMetrics.threadTopInset : SidebarMetrics.threadTopInsetUnderIcon
                        )
                        .padding(.bottom, SidebarMetrics.threadBottomInset)
                        .offset(x: columns.threadCenter - SidebarMetrics.threadWidth / 2)
                }
                // Keeps the gaps the unread dots cut to the thread, not the page.
                .compositingGroup()
                .padding(.top, SidebarMetrics.threadLeadIn)
            Button(action: showAll) {
                HStack(spacing: SidebarMetrics.allTopicsChevronSpacing) {
                    Text("All topics")
                    Image(systemName: "chevron.right")
                        .imageScale(.small)
                }
                .font(.footnote.weight(.medium))
                .foregroundStyle(SidebarTone.readTopic)
                .padding(.leading, SidebarMetrics.rowPadding + columns.titleInset)
                .frame(maxWidth: .infinity, minHeight: SidebarMetrics.rowMinHeight, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
    }
}

/// The hairline between one channel's block and the next, inset to the names and run to
/// the trailing edge, as a plain list draws it.
struct SidebarSeparator: View {
    var isHidden = false
    private let columns = SidebarColumns()

    var body: some View {
        Divider()
            .opacity(isHidden ? 0 : 1)
            .padding(.leading, SidebarMetrics.rowPadding + columns.titleInset)
            .padding(.trailing, -SidebarMetrics.rowPadding)
            .padding(.vertical, columns.separatorSpacing)
    }
}

#if DEBUG
/// Every state a channel list row can be in, side by side, for reviewing the design.
/// Opened by launching with `-sidebarGallery YES`.
struct SidebarGallery: View {
    static let launchKey = "sidebarGallery"

    private static let headerTopPadding: CGFloat = 16

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header("Forum, read, nothing selected")
                ChannelRowLabel(name: "core-infra-meta", isForum: true)
                TopicThread(showAll: {}) {
                    TopicRowLabel(name: "CVE watch")
                    TopicRowLabel(name: "geocoder")
                }
                SidebarSeparator()
                header("Plain channel, read / unread / mention / selected")
                ChannelRowLabel(name: "fcast")
                ChannelRowLabel(name: "futo-pay", unreadCount: 4)
                ChannelRowLabel(name: "mobile", isRestricted: true, unreadCount: 3, mentionCount: 2)
                ChannelRowLabel(name: "announcements", isPinned: true, isSelected: true)
                SidebarSeparator(isHidden: true)
                header("Forum, unread topics, one selected")
                ChannelRowLabel(name: "futo-home", isForum: true, unreadCount: 7, mentionCount: 1)
                TopicThread(showAll: {}) {
                    TopicRowLabel(name: "OS advisories", unreadCount: 2, isSelected: true)
                    TopicRowLabel(name: "Android Wut", unreadCount: 5)
                    TopicRowLabel(name: "Development")
                    TopicRowLabel(name: "A topic with a long name that wraps onto a second line in the list")
                }
                SidebarSeparator(isHidden: true)
                header("Forum selected (general chat), private, pinned")
                ChannelRowLabel(name: "futo-staff-general", isForum: true, isRestricted: true, isPinned: true, isSelected: true)
                TopicThread(isChannelSelected: true, showAll: {}) {
                    TopicRowLabel(name: "Timesheets & Expenses")
                    TopicRowLabel(name: "Round one arcade", unreadCount: 1)
                }
                SidebarSeparator()
                header("Promoted topic, long channel name")
                ChannelRowLabel(name: "Monday Lunch", isTopic: true, isRestricted: true, unreadCount: 2)
                ChannelRowLabel(name: "a-channel-with-a-rather-long-name-for-the-list", isRestricted: true, mentionCount: 3)
            }
            .padding(.horizontal, SidebarMetrics.rowPadding)
        }
    }

    private func header(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.orange)
            .padding(.top, Self.headerTopPadding)
            .padding(.leading, SidebarMetrics.rowPadding)
    }
}
#endif
