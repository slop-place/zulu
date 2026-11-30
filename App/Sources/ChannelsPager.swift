import SwiftUI
import ZuluStore

/// What the Channels tab shows: one group, the channels no group has claimed, or every
/// channel at once.
enum ChannelsPage: Hashable, Identifiable, RawRepresentable {
    case all
    case unfiled
    case group(String)

    private static let allValue = "all"
    private static let unfiledValue = "unfiled"
    private static let groupPrefix = "group:"

    init?(rawValue: String) {
        switch rawValue {
        case Self.allValue: self = .all
        case Self.unfiledValue: self = .unfiled
        default:
            guard rawValue.hasPrefix(Self.groupPrefix) else { return nil }
            self = .group(String(rawValue.dropFirst(Self.groupPrefix.count)))
        }
    }

    var rawValue: String {
        switch self {
        case .all: Self.allValue
        case .unfiled: Self.unfiledValue
        case .group(let id): Self.groupPrefix + id
        }
    }

    var id: String { rawValue }

    var section: ShellSection {
        switch self {
        case .all: .all
        case .unfiled: .unfiled
        case .group(let id): .group(id)
        }
    }
}

extension AppModel {
    /// The pages the strip offers, in the user's group order. The unfiled channels get a
    /// page only while there are some, or while there are no groups to show instead.
    var channelsPages: [ChannelsPage] {
        let groups = groups.map { ChannelsPage.group($0.id) }
        let hasUnfiled = !unfiledChannels.isEmpty || !unfiledPromoted.isEmpty || !unfiledMentionedHidden.isEmpty
        return hasUnfiled || groups.isEmpty ? groups + [.unfiled] : groups
    }
}

/// The Channels tab's list: a strip of group icons over pages that swipe between groups.
/// "All channels" is a page of its own, reached from the tab's menu rather than the strip.
struct ChannelsPager: View {
    @Binding var page: ChannelsPage
    let open: (AppModel.Destination) -> Void
    @Binding var showingReorder: Bool

    @Environment(AppModel.self) private var model

    var body: some View {
        let pages = model.channelsPages
        Group {
            if page == .all || !pages.contains(page) {
                list(for: page)
            } else {
                TabView(selection: $page) {
                    ForEach(pages) { item in
                        list(for: item).tag(item)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
            }
        }
        // In the bar's area, so lists scroll under it with the bar's soft edge.
        .safeAreaBar(edge: .top) {
            if pages.count > 1 {
                GroupStrip(pages: pages, selection: $page)
            }
        }
    }

    /// Only the page on screen can present the reorder sheet; a neighbour kept alive by the
    /// pager would present a second one.
    private func list(for item: ChannelsPage) -> some View {
        SectionList(
            section: item.section,
            open: open,
            showingReorder: item == page ? $showingReorder : .constant(false)
        )
    }
}

/// One icon per group, with what is waiting in each, so every group is one tap away.
struct GroupStrip: View {
    let pages: [ChannelsPage]
    @Binding var selection: ChannelsPage

    @Environment(AppModel.self) private var model

    private static let spacing: CGFloat = 4
    private static let iconSize: CGFloat = 48
    /// Wide enough for a short group name under its icon; longer ones are cut short.
    private static let itemWidth: CGFloat = 72
    private static let nameSpacing: CGFloat = 5
    private static let highlightPadding: CGFloat = 6
    private static let highlightRadius: CGFloat = 16
    private static let horizontalPadding: CGFloat = 10
    private static let verticalPadding: CGFloat = 4

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: Self.spacing) {
                    ForEach(pages) { item in
                        button(for: item).id(item)
                    }
                }
                .padding(.horizontal, Self.horizontalPadding)
                .padding(.vertical, Self.verticalPadding)
            }
            .scrollIndicators(.hidden)
            .onChange(of: selection) { _, item in
                withAnimation { proxy.scrollTo(item, anchor: .center) }
            }
        }
    }

    private func button(for item: ChannelsPage) -> some View {
        let isSelected = item == selection
        return Button {
            withAnimation { selection = item }
        } label: {
            VStack(spacing: Self.nameSpacing) {
                icon(for: item)
                    .overlay(alignment: .topTrailing) { StripBadge(counts: counts(for: item)) }
                Text(name(of: item))
                    .font(.caption2.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? SidebarTone.unread : TextTone.secondary)
                    .lineLimit(1)
            }
            .frame(width: Self.itemWidth)
            .padding(.vertical, Self.highlightPadding)
            .background(
                isSelected ? Color(.tertiarySystemFill) : .clear,
                in: RoundedRectangle(cornerRadius: Self.highlightRadius)
            )
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name(of: item))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private func icon(for item: ChannelsPage) -> some View {
        if case .group(let id) = item, let group = model.groups.first(where: { $0.id == id }) {
            GroupAvatar(name: group.name, icon: group.icon, size: Self.iconSize)
        } else {
            Image(systemName: "number")
                .font(.headline)
                .foregroundStyle(.secondary)
                .frame(width: Self.iconSize, height: Self.iconSize)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: GroupAvatar.cornerRadius(for: Self.iconSize)))
        }
    }

    private func name(of item: ChannelsPage) -> String {
        item == .unfiled ? "Ungrouped" : model.title(of: item.section)
    }

    private func counts(for item: ChannelsPage) -> StripBadge.Counts {
        switch item {
        case .group(let id):
            let group = model.groups.first { $0.id == id }
            return .init(mentions: group?.mentionCount ?? 0, unread: group?.unreadCount ?? 0)
        case .unfiled:
            return .init(mentions: model.unfiledMentionCount, unread: model.unfiledHasUnread ? 1 : 0)
        case .all:
            return .init(mentions: 0, unread: 0)
        }
    }
}

/// A mention count in red, or a quiet dot for unread messages that mention no one.
private struct StripBadge: View {
    struct Counts {
        let mentions: Int
        let unread: Int
    }

    let counts: Counts

    private static let offset: CGFloat = 5
    private static let dotSize: CGFloat = 9
    private static let countPadding: CGFloat = 5
    private static let countMinSide: CGFloat = 18

    var body: some View {
        Group {
            if counts.mentions > 0 {
                Text(counts.mentions, format: .number)
                    .font(.caption2.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.horizontal, Self.countPadding)
                    .frame(minWidth: Self.countMinSide, minHeight: Self.countMinSide)
                    .background(.red, in: Capsule())
            } else if counts.unread > 0 {
                Circle()
                    .fill(.secondary)
                    .frame(width: Self.dotSize, height: Self.dotSize)
            }
        }
        .offset(x: Self.offset, y: -Self.offset)
    }
}
