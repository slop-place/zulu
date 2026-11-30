import SwiftUI
import ZuluStore

/// The day and unread dividers above a message. A message that starts a day and is also
/// the first unread gets one divider carrying both labels, not two stacked rules.
struct ConversationDivider: View {
    let date: Date?
    let unread: Bool

    /// The same on both platforms, so a divider sits the same distance from the message above.
    static let topSpacing: CGFloat = 16

    var body: some View {
        if let date {
            DayDivider(date: date, unread: unread)
        } else if unread {
            UnreadDivider()
        }
    }
}

private enum DividerStyle {
    static let spacing: CGFloat = 8
    static let unreadLine = Color.red.opacity(0.5)
}

struct UnreadDivider: View {
    var body: some View {
        HStack(spacing: DividerStyle.spacing) {
            Rectangle().fill(DividerStyle.unreadLine).frame(height: 1)
            UnreadLabel()
            Rectangle().fill(DividerStyle.unreadLine).frame(height: 1)
        }
    }
}

private struct UnreadLabel: View {
    @Environment(\.textScale) private var scale

    var body: some View {
        Text("Unread").font(.scaled(.caption, by: scale).weight(.semibold)).foregroundStyle(.red).fixedSize()
    }
}

struct DayDivider: View {
    let date: Date
    var unread = false
    @Environment(\.textScale) private var scale

    private var label: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return String(localized: "Today") }
        if calendar.isDateInYesterday(date) { return String(localized: "Yesterday") }
        let format: Date.FormatStyle = calendar.isDate(date, equalTo: .now, toGranularity: .year)
            ? .dateTime.weekday(.wide).month(.wide).day()
            : .dateTime.weekday(.wide).month(.wide).day().year()
        return date.formatted(format)
    }

    var body: some View {
        HStack(spacing: DividerStyle.spacing) {
            Rectangle().fill(.separator).frame(height: 1)
            Text(label).font(.scaled(.caption, by: scale).weight(.semibold)).foregroundStyle(TextTone.secondary).fixedSize()
            if unread { UnreadLabel() }
            Rectangle().fill(unread ? AnyShapeStyle(DividerStyle.unreadLine) : AnyShapeStyle(.separator)).frame(height: 1)
        }
    }
}

struct MessageRow: View {
    let message: MessageRecord
    var startsGroup = true
    var reactions: [ReactionGroup] = []

    static let avatarSize: CGFloat = 36
    static let gutterSpacing: CGFloat = 10
    static let headerSpacing: CGFloat = 3

    var body: some View {
        HStack(alignment: .top, spacing: Self.gutterSpacing) {
            if startsGroup {
                SenderAvatar(
                    name: message.senderName,
                    userID: message.senderID,
                    url: message.senderAvatar,
                    size: Self.avatarSize
                )
            } else {
                // Continuations keep the text aligned under the header above them.
                Color.clear.frame(width: Self.avatarSize, height: 1)
            }

            VStack(alignment: .leading, spacing: Self.headerSpacing) {
                if startsGroup {
                    MessageHeader(name: message.senderName, date: message.date, edited: message.editedAt != nil) {
                        #if os(macOS)
                        MacHeaderActions(message: message)
                        #endif
                    }
                }
                MessageContent(message: message).messageActions(message, reactions: reactions)
            }
        }
    }
}

/// Shared with the pending row, so a sent message's header does not shift when the
/// server's copy replaces it. `trailing` sits after the time: the Mac puts its
/// reaction button there.
struct MessageHeader<Trailing: View>: View {
    let name: String
    let date: Date
    let edited: Bool
    @ViewBuilder let trailing: () -> Trailing
    @Environment(\.textScale) private var scale

    /// The Mac's subheadline is two points under its 13pt body, which made names read as captions.
    private static var nameStyle: Font.TextStyle {
        #if os(macOS)
        .body
        #else
        .subheadline
        #endif
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(name).font(.scaled(Self.nameStyle, by: scale).weight(.semibold)).lineLimit(1)
            Text(date, format: .dateTime.hour().minute())
                .font(.scaled(.caption, by: scale)).foregroundStyle(TextTone.tertiary)
                .fixedSize()
            if edited {
                Text("edited").font(.scaled(.caption2, by: scale)).foregroundStyle(TextTone.tertiary).fixedSize()
            }
            trailing()
        }
    }
}

extension MessageHeader where Trailing == EmptyView {
    init(name: String, date: Date, edited: Bool) {
        self.init(name: name, date: date, edited: edited) { EmptyView() }
    }
}

struct Avatar: View {
    let name: String
    var size: CGFloat = 36

    private var tint: Color {
        // Swift reseeds hashValue per process, so a name would change colour on every
        // launch. This one is stable.
        let palette: [Color] = [.blue, .green, .orange, .purple, .pink, .teal, .indigo]
        let seed = name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFFFF }
        return palette[seed % palette.count]
    }

    var body: some View {
        Circle()
            .fill(tint.gradient)
            .frame(width: size, height: size)
            .overlay(
                Text(name.prefix(1).uppercased())
                    .font(.system(size: size * 0.45, weight: .semibold))
                    .foregroundStyle(.white)
            )
    }
}
