import AppKit
import GRDB
import SwiftUI
import ZuluStore

/// The Mac shell: a group rail and a channel list in one sidebar, a conversation beside
/// them. Or, chosen in Settings, laid out the way the foldable's is: a sidebar of the
/// sections, each section's list beside it, and the conversation.
///
/// The iOS drawer exists because a phone has room for one column at a time. A Mac window
/// does not have that problem, so the same information is laid out rather than stacked —
/// which is why this is its own view and not the drawer with the gesture taken out.
struct MacShellView: View {
    @Environment(AppModel.self) private var model
    @Environment(MacUIState.self) private var ui

    @State private var feed = SidebarFeed()
    @State private var expanded: Set<Int> = []
    @State private var columns: NavigationSplitViewVisibility = .all

    @State private var renamingChannel: ChannelSummary?
    @State private var renamingPromoted: PromotedTopicSummary?
    @State private var aliasDraft = ""
    @State private var newGroupName = ""
    @State private var sectionFollowedDestination = false

    @AppStorage(MacSidebarSettings.showsRecentKey) private var showsRecent = true
    @AppStorage(MacSidebarSettings.pinsUnreadDMsKey) private var pinsUnreadDMs = true
    @AppStorage(MacSidebarLayout.storageKey) private var layout = MacSidebarLayout.standard
    @Environment(\.textScale) private var textScale

    /// The rail layout's sidebar, widened with the text size so names and previews keep
    /// their room.
    private static let sidebarWidth = (min: CGFloat(300), ideal: CGFloat(360), max: CGFloat(480))

    var body: some View {
        alerts(sheets(split))
    }

    /// The split view and the state it keeps in step. Its presentations hang off it in
    /// two further steps, because one chain of fifteen modifiers is more than the type
    /// checker will take in a single expression.
    private var split: some View {
        @Bindable var ui = ui
        return Group {
            switch layout {
            case .rail:
                NavigationSplitView(columnVisibility: $columns) {
                    sidebar
                        .navigationSplitViewColumnWidth(
                            min: Self.sidebarWidth.min * textScale,
                            ideal: Self.sidebarWidth.ideal * textScale,
                            max: Self.sidebarWidth.max * textScale
                        )
                } detail: {
                    MacDetailView()
                }
            case .sections:
                NavigationSplitView(columnVisibility: $columns) {
                    sections
                        .navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 280)
                } content: {
                    // The window's title, with three columns: what the section is and
                    // whether the queue is live, as the foldable titles its list.
                    list
                        .navigationTitle(listTitle)
                        .navigationSubtitle(listSubtitle)
                        .navigationSplitViewColumnWidth(min: 260, ideal: 300, max: 440)
                } detail: {
                    MacDetailView()
                }
            }
        }
        .onChange(of: model.destination) { _, destination in
            guard let destination else { return }
            ui.remember(destination, in: section(for: destination))
            // Recent and All list conversations from every section, so what was opened
            // from them is remembered there as well as where it lives.
            if ui.section.spansSections { ui.remember(destination, in: ui.section) }
        }
        .onChange(of: ui.section) { _, section in
            if section.spansSections {
                if let last = ui.lastDestination(in: section) { model.destination = last }
                return
            }
            guard model.destination.map(self.section(for:)) != section else { return }
            model.destination = ui.lastDestination(in: section)
        }
        .onChange(of: feedContent, initial: true) { feed.show(feedContent, model: model) }
        // The remembered destination comes back before the groups do, so the section
        // follows it once the groups are known — and only once, or switching sections
        // by hand would keep snapping back.
        .onChange(of: model.groups.count, initial: true) {
            guard !sectionFollowedDestination, let destination = model.destination else { return }
            ui.section = section(for: destination)
            // The first pass runs before the groups observation has delivered anything,
            // and lands every channel in "unfiled". Only a pass that could see the groups
            // settles it; if the realm has none, nothing ever changes the count again.
            sectionFollowedDestination = !model.groups.isEmpty
        }
        .onChange(of: model.pendingGroupToEdit) { _, id in
            guard let id else { return }
            ui.section = .group(id)
            ui.editingGroup = MacUIState.GroupBox(id: id)
            model.pendingGroupToEdit = nil
        }
        .onChange(of: showsRecent, initial: true) {
            if !showsRecent, ui.section == .recent { ui.section = model.groups.first.map { .group($0.id) } ?? .unfiled }
        }
    }

    private func sheets(_ content: some View) -> some View {
        @Bindable var ui = ui
        return content
            .sheet(isPresented: $ui.showingQuickSwitcher) { MacQuickSwitcher() }
            .sheet(item: $ui.messageSearch) { request in
                MacMessageSearch(model: model, from: request.origin)
            }
            .sheet(isPresented: $ui.showingNewMessage) { MacNewMessageSheet() }
            .sheet(isPresented: $ui.showingHidden) { MacHiddenChannelsSheet() }
            .sheet(item: $ui.newTopicChannel) { box in MacNewTopicSheet(channel: box.channel) }
            .sheet(item: $ui.mutedTopicsChannel) { box in MacMutedTopicsSheet(channel: box.channel) }
            .sheet(item: $ui.editingGroup) { box in MacGroupEditor(groupID: box.id) }
    }

    private func alerts(_ content: some View) -> some View {
        @Bindable var ui = ui
        return content
            .alert("New Group", isPresented: $ui.showingNewGroup) {
                TextField("Name", text: $newGroupName)
                Button("Cancel", role: .cancel) { newGroupName = "" }
                Button("Create") {
                    let name = newGroupName.trimmingCharacters(in: .whitespaces)
                    newGroupName = ""
                    guard !name.isEmpty else { return }
                    model.createGroup(named: name)
                }
            } message: {
                Text("Group channels however you like. Groups stay on your devices — Zulip never learns they exist.")
            }
            .alert("Rename for Me", isPresented: Binding(
                get: { renamingChannel != nil },
                set: { if !$0 { renamingChannel = nil } }
            )) {
                TextField("Name", text: $aliasDraft)
                Button("Cancel", role: .cancel) {}
                if let channel = renamingChannel, model.alias(forChannel: channel.id) != nil {
                    Button("Use Real Name", role: .destructive) {
                        model.setAlias(nil, forChannel: channel.id)
                    }
                }
                Button("Save") {
                    if let channel = renamingChannel { model.setAlias(aliasDraft, forChannel: channel.id) }
                }
            } message: {
                Text("Only you see this name. Mentions and links still use the real one.")
            }
            .alert("Rename for Me", isPresented: Binding(
                get: { renamingPromoted != nil },
                set: { if !$0 { renamingPromoted = nil } }
            )) {
                TextField("Name", text: $aliasDraft)
                Button("Cancel", role: .cancel) {}
                Button("Use Real Name", role: .destructive) {
                    if let p = renamingPromoted {
                        model.setAlias(nil, forPromotedTopic: p.topic, inChannel: p.channelID)
                    }
                }
                Button("Save") {
                    if let p = renamingPromoted {
                        model.setAlias(aliasDraft, forPromotedTopic: p.topic, inChannel: p.channelID)
                    }
                }
            } message: {
                Text("Only you see this name.")
            }
            .confirmationDialog(
                "Mark everything as read?",
                isPresented: $ui.confirmingMarkAllRead,
                titleVisibility: .visible
            ) {
                Button("Mark All as Read") { Task { await model.markAllRead() } }
            } message: {
                Text("Every channel, topic and direct message, on every device.")
            }
            .confirmationDialog(
                "Sign out of \(model.account?.email ?? "this account")?",
                isPresented: $ui.confirmingSignOut,
                titleVisibility: .visible
            ) {
                Button("Sign Out", role: .destructive) {
                    ui.forgetSectionDestinations()
                    Task { await model.signOut() }
                }
            } message: {
                Text("Your channel groups, renames and hidden channels on this Mac are removed with it.")
            }
    }

    // MARK: sidebar

    private var sidebar: some View {
        HStack(spacing: 0) {
            MacRail()
            Divider()
            list
        }
        // A bar with a hard edge, so rows scrolling under it stop at its top rather than
        // showing through.
        .safeAreaBar(edge: .bottom, spacing: 0) { MacSidebarFooter() }
        .scrollEdgeEffectStyle(.hard, for: .bottom)
    }

    /// The foldable's tabs, as a Mac draws a tab bar given the room: a sidebar of them,
    /// each with what needs an answer counted beside it.
    private var sections: some View {
        List(selection: sectionBinding) {
            if showsRecent {
                Label("Recent", systemImage: "clock")
                    .tag(SidebarSection.recent)
                    .contextMenu {
                        Button("Mark All as Read…") { ui.confirmingMarkAllRead = true }
                    }
            }
            Label("Direct Messages", systemImage: "bubble.left.and.bubble.right")
                // Every direct message is addressed to you, so each unread one counts.
                .badge(model.dms.reduce(0) { $0 + $1.unreadCount })
                .tag(SidebarSection.dms)
            Section("Groups") {
                ForEach(model.groups) { group in
                    Label {
                        Text(group.name)
                    } icon: {
                        MacGroupAvatar(name: group.name, icon: group.icon, size: 18)
                    }
                    .badge(group.mentionCount)
                    .tag(SidebarSection.group(group.id))
                    .contextMenu {
                        Button("Edit Group…") { ui.editingGroup = MacUIState.GroupBox(id: group.id) }
                        NotificationLevelMenu.group(group.id, model: model)
                        Button("Delete Group", role: .destructive) {
                            if ui.section == .group(group.id) { ui.section = .unfiled }
                            model.deleteGroup(id: group.id)
                        }
                    }
                }
                .onMove { source, destination in
                    var ids = model.groups.map(\.id)
                    ids.move(fromOffsets: source, toOffset: destination)
                    model.reorderGroups(ids)
                }
                Button {
                    ui.showingNewGroup = true
                } label: {
                    Label("New Group", systemImage: "plus")
                        .foregroundStyle(TextTone.secondary)
                }
                .buttonStyle(.plain)
                .selectionDisabled()
            }
            Section("Channels") {
                Label(model.groups.isEmpty ? "Channels" : "Unfiled", systemImage: "number")
                    .badge(model.unfiledMentionCount)
                    .tag(SidebarSection.unfiled)
                Label("All Channels", systemImage: "square.grid.2x2")
                    .tag(SidebarSection.all)
            }
        }
        .listStyle(.sidebar)
        .safeAreaBar(edge: .bottom, spacing: 0) { MacSidebarFooter() }
        .scrollEdgeEffectStyle(.hard, for: .bottom)
    }

    /// Clicking blank sidebar leaves the section as it was.
    private var sectionBinding: Binding<SidebarSection?> {
        Binding(
            get: { ui.section },
            set: { if let section = $0 { ui.section = section } }
        )
    }

    /// Rows carry a `tag`, not a `NavigationLink`. In a `List(selection:)` driving a
    /// split view's detail column, a link has nothing to push onto and the row simply
    /// does not respond.
    private var list: some View {
        List(selection: destinationBinding) {
            let membership = ui.section == .all ? channelGroups : [:]
            // A direct message that needs an answer is pinned above whatever section is
            // showing, so it is never hidden behind a rail switch. It stays while it is
            // the open conversation, rather than vanishing the moment it is read.
            if pinsUnreadDMs, ui.section != .dms, ui.section != .recent, !pinnedDMs.isEmpty {
                Section {
                    ForEach(pinnedDMs) { dm in dmRow(dm) }
                } header: { MacSidebarHeader(title: "Direct Messages") }
            }
            if ui.section == .all {
                allSections(membership: membership)
            } else {
                Section { sectionRows }
            }
            // A hidden channel someone mentioned you in, listed until the mention is read.
            if ui.section != .dms, ui.section != .recent, !mentionedHidden.isEmpty {
                Section {
                    ForEach(mentionedHidden) { channel in
                        channelRow(channel, groupID: ui.section == .all ? membership[channel.id] : currentGroupID)
                    }
                } header: { MacSidebarHeader(title: "Hidden") }
            }
        }
        .listStyle(.sidebar)
        // The column's navigation title does not render on macOS 26, so the list says
        // what it is at its top, the way Mail's sidebar does.
        .safeAreaInset(edge: .top, spacing: 0) { listHeader }
        .toolbar {
            if ui.section == .dms {
                ToolbarItem {
                    Button("New Message", systemImage: "square.and.pencil") {
                        ui.showingNewMessage = true
                    }
                    .help("New Message (⌘N)")
                }
            }
        }
        // A DM row moving from the DM section into the pinned section leaves a stale
        // copy drawn over the first channel. A fresh list per section has nothing to move.
        .id(ui.section)
    }

    private var pinnedDMs: [DMSummary] {
        model.dms.filter { $0.unreadCount > 0 || model.destination == .dm($0.dmKey) }
    }

    private func dmRow(_ dm: DMSummary) -> some View {
        MacDMRow(dm: dm)
            .tag(AppModel.Destination.dm(dm.dmKey))
            .contextMenu {
                Button("Mark as Read") {
                    Task { await model.markConversationRead(.dm(key: dm.dmKey)) }
                }
                .disabled(dm.unreadCount == 0)
            }
    }

    @ViewBuilder
    private var sectionRows: some View {
        if ui.section == .recent {
            ForEach(recentEntries) { entry in
                // A row whose entry has not changed is not laid out again.
                MacRecentRow(entry: entry, scale: textScale)
                    .equatable()
                    .requestsNewestMessage(of: entry.missingNewest)
                    .tag(entry.destination)
                    .contextMenu {
                        Button("Mark as Read") { Task { await model.markRead(entry) } }
                            .disabled(entry.unreadCount == 0)
                        if case .topic(let channelID, let name, _) = entry.destination {
                            NotificationLevelMenu.topic(name, inChannel: channelID, model: model)
                        } else if case .channel(let id) = entry.destination {
                            NotificationLevelMenu.channel(id, model: model)
                        }
                    }
            }
            if recentEntries.isEmpty {
                Text(emptyListMessage)
                    .font(.callout)
                    .foregroundStyle(TextTone.secondary)
                    .selectionDisabled()
            }
        } else if ui.section == .dms {
            if model.dms.isEmpty {
                Text("No direct messages yet.")
                    .font(.callout)
                    .foregroundStyle(TextTone.secondary)
                    .selectionDisabled()
            }
            ForEach(model.dms) { dm in dmRow(dm) }
        } else {
            ForEach(entries) { entry in entryRow(entry, groupID: currentGroupID) }
            .onMove { source, destination in
                var ordered = entries
                ordered.move(fromOffsets: source, toOffset: destination)
                model.reorderSidebar(ordered.map(\.slot))
            }
            if entries.isEmpty {
                Text(emptyListMessage)
                    .font(.callout)
                    .foregroundStyle(TextTone.secondary)
                    .selectionDisabled()
            }
        }
    }

    @ViewBuilder
    private func entryRow(_ entry: SidebarEntry, groupID: String?) -> some View {
        switch entry {
        case .promoted(let topic):
            promotedRow(topic, groupID: groupID)
        case .channel(let channel):
            channelRow(channel, groupID: groupID)
        }
    }

    /// Every channel, each group as its own section in rail order, then the unfiled ones.
    @ViewBuilder
    private func allSections(membership: [Int: String]) -> some View {
        let byGroup = Dictionary(grouping: entries) { groupID(of: $0, membership: membership) }
        ForEach(model.groups) { group in
            if let rows = byGroup[group.id] {
                Section {
                    ForEach(rows) { entry in entryRow(entry, groupID: group.id) }
                } header: { MacSidebarHeader(title: group.name) }
            }
        }
        if let rows = byGroup[nil] {
            Section {
                ForEach(rows) { entry in entryRow(entry, groupID: nil) }
            } header: { MacSidebarHeader(title: "Unfiled") }
        }
        if entries.isEmpty {
            Text(emptyListMessage)
                .font(.callout)
                .foregroundStyle(TextTone.secondary)
                .selectionDisabled()
        }
    }

    /// Which group claims each channel, read once per pass rather than once per row.
    private var channelGroups: [Int: String] {
        var membership: [Int: String] = [:]
        for group in model.groups {
            for id in model.channelIDs(inGroup: group.id) { membership[id] = group.id }
        }
        return membership
    }

    private func groupID(of entry: SidebarEntry, membership: [Int: String]) -> String? {
        switch entry {
        case .channel(let channel): membership[channel.id]
        case .promoted(let topic): topic.groupID
        }
    }

    /// The section's name, and a menu for what is not on the rail.
    private var listHeader: some View {
        HStack {
            Text(listTitle)
                .font(Font.scaled(.headline, by: textScale))
                .lineLimit(1)
            Spacer(minLength: 4)
            Menu {
                Toggle("All Channels", isOn: Binding(
                    get: { ui.section == .all },
                    set: { ui.section = $0 ? .all : (model.groups.first.map { .group($0.id) } ?? .unfiled) }
                ))
                Divider()
                Button("New Group…") { ui.showingNewGroup = true }
                Button("Hidden Channels…") { ui.showingHidden = true }
                Divider()
                Button("Mark All as Read…") { ui.confirmingMarkAllRead = true }
            } label: {
                Image(systemName: "ellipsis")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("More")
        }
        .padding(.horizontal, Self.listHeaderInset)
        .padding(.vertical, Self.listHeaderVerticalInset)
    }

    private static let listHeaderInset: CGFloat = 16
    private static let listHeaderVerticalInset: CGFloat = 6

    /// The list writes straight into the model, so the rail, the menu bar and the quick
    /// switcher all move the same selection. Deselecting is ignored: an empty detail
    /// column is never what a click on blank sidebar meant.
    private var destinationBinding: Binding<AppModel.Destination?> {
        Binding(
            get: { model.destination },
            set: { if let destination = $0 { model.destination = destination } }
        )
    }

    /// A forum's row opens its general chat — the conversation people mean when they
    /// say the channel's name — not a list to pick from first. The topic page is one
    /// click further: the "All topics" row underneath, or the toolbar of any topic in it.
    @ViewBuilder
    private func channelRow(_ channel: ChannelSummary, groupID: String?) -> some View {
        if channel.rendersAsForum {
            DisclosureGroup(isExpanded: binding(forChannel: channel.id)) {
                MacTopicRows(channel: channel, groupID: groupID)
            } label: {
                MacSidebarRow(
                    title: channel.name,
                    symbol: "bubble.left.and.text.bubble.right",
                    restricted: channel.isRestricted,
                    pinned: channel.pinned,
                    unread: channel.rowUnreadCount,
                    mentions: channel.rowMentionCount
                )
            }
            .tag(model.forumRowDestination(for: channel))
            .contextMenu { channelMenu(channel, groupID: groupID) }
            // Collapsing a forum hides what was read, never what is waiting.
            if !expanded.contains(channel.id) {
                ForEach(unreadTopics(in: channel)) { topic in
                    MacTopicRow(topic: topic, channel: channel, groupID: groupID)
                        .padding(.leading, Self.collapsedTopicIndent)
                        .moveDisabled(true)
                }
            }
        } else {
            MacSidebarRow(
                title: channel.name,
                symbol: "number",
                restricted: channel.isRestricted,
                pinned: channel.pinned,
                unread: channel.unreadCount,
                mentions: channel.rowMentionCount
            )
            .tag(AppModel.Destination.channel(channel.id))
            .contextMenu { channelMenu(channel, groupID: groupID) }
        }
    }

    /// Lines a collapsed forum's unread topics up with the rows it shows when open.
    private static let collapsedTopicIndent: CGFloat = 16

    private func unreadTopics(in channel: ChannelSummary) -> [TopicSummary] {
        let generalChat = channel.generalChatName
        return (model.recentTopics[channel.id] ?? [])
            .filter { $0.unreadCount > 0 && $0.name != generalChat }
    }

    @ViewBuilder
    private func channelMenu(_ channel: ChannelSummary, groupID: String?) -> some View {
        Button("Mark as Read") { Task { await model.markChannelRead(channel.id) } }
            .disabled(channel.unreadCount == 0)
        if channel.rendersAsForum {
            Button("All Topics") { model.destination = .channel(channel.id) }
            Button("New Topic…") { ui.newTopicChannel = ChannelSummaryBox(channel: channel) }
        }
        Divider()
        Button(channel.pinned ? "Unpin" : "Pin to Top") {
            Task { await model.setPinned(!channel.pinned, forChannel: channel.id) }
        }
        Button("Rename for Me…") {
            aliasDraft = model.alias(forChannel: channel.id) ?? ""
            renamingChannel = channel
        }
        if mentionedHidden.contains(where: { $0.id == channel.id }) {
            Button("Unhide Channel") { model.setHidden(false, forChannel: channel.id) }
        } else {
            Button("Hide Channel") { model.setHidden(true, forChannel: channel.id) }
        }
        Button("Muted Topics…") { ui.mutedTopicsChannel = ChannelSummaryBox(channel: channel) }
        NotificationLevelMenu.channel(channel.id, model: model)
        Divider()
        Menu("Move to Group") {
            Button("Unfiled") { model.moveChannel(channel.id, toGroup: nil) }
                .disabled(groupID == nil)
            ForEach(model.groups) { group in
                Button(group.name) { model.moveChannel(channel.id, toGroup: group.id) }
                    .disabled(groupID == group.id)
            }
        }
        Picker("Show As", selection: Binding(
            get: { model.modeOverride(forChannel: channel.id) },
            set: { model.setMode($0, forChannel: channel.id) }
        )) {
            Text("Automatic").tag(ChannelMode?.none)
            ForEach(ChannelMode.allCases, id: \.self) { mode in
                Text(mode.label).tag(ChannelMode?.some(mode))
            }
        }
    }

    /// A promoted topic gets exactly the row a channel gets. It is a channel as far as
    /// the sidebar is concerned; its origin rides underneath because the name alone
    /// rarely says where it lives.
    private func promotedRow(_ promoted: PromotedTopicSummary, groupID: String?) -> some View {
        MacSidebarRow(
            title: promoted.displayName,
            subtitle: "#\(promoted.channelName)",
            symbol: "number",
            restricted: promoted.isRestricted,
            unread: promoted.unreadCount,
            mentions: promoted.mentionCount
        )
        .tag(AppModel.Destination.topic(
            channelID: promoted.channelID, name: promoted.topic, channelName: promoted.channelName
        ))
        .contextMenu {
            Button("Mark as Read") {
                Task {
                    await model.markConversationRead(.topic(
                        channelID: promoted.channelID, name: promoted.topic,
                        channelName: promoted.channelName
                    ))
                }
            }
            .disabled(promoted.unreadCount == 0)
            Divider()
            Button("Rename for Me…") {
                aliasDraft = promoted.displayName
                renamingPromoted = promoted
            }
            Button("Remove from Sidebar") {
                model.demote(topic: promoted.topic, inChannel: promoted.channelID)
            }
            NotificationLevelMenu.topic(promoted.topic, inChannel: promoted.channelID, model: model)
            Divider()
            Menu("Move to Group") {
                Button("Unfiled") {
                    model.setGroup(nil, forPromotedTopic: promoted.topic, inChannel: promoted.channelID)
                }
                .disabled(groupID == nil)
                ForEach(model.groups) { group in
                    Button(group.name) {
                        model.setGroup(group.id, forPromotedTopic: promoted.topic, inChannel: promoted.channelID)
                    }
                    .disabled(groupID == group.id)
                }
            }
        }
    }

    private var entries: [SidebarEntry] {
        SidebarEntry.merged(channels: feed.rows.channels, promoted: feed.rows.promoted)
    }

    private var recentEntries: [RecentEntry] { feed.recent }

    /// Hidden channels with a mention waiting, surfaced so the rail's count can be answered.
    private var mentionedHidden: [ChannelSummary] { feed.rows.mentionedHidden }

    private var listTitle: String {
        switch ui.section {
        case .recent: "Recent"
        case .dms: "Direct Messages"
        case .unfiled: model.groups.isEmpty ? "Channels" : "Unfiled"
        case .group(let id): model.groups.first { $0.id == id }?.name ?? "Channels"
        case .all: "All Channels"
        }
    }

    /// What the foldable's list says under its title: whether the queue is live.
    private var listSubtitle: String {
        switch model.status {
        case .live: ""
        case .connecting: "Connecting…"
        case .failed: "Offline"
        case .idle: "Not connected"
        }
    }

    private var emptyListMessage: String {
        switch ui.section {
        case .recent: model.allChannels.isEmpty ? "Syncing your channels…" : "Nothing has happened yet."
        case .group: "No channels in this group yet. Right-click its icon on the rail to edit it."
        case .all: model.allChannels.isEmpty ? "Syncing your channels…" : "No channels yet."
        case .unfiled: model.allChannels.isEmpty ? "Syncing your channels…" : "Every channel is filed into a group."
        case .dms: ""
        }
    }

    private var currentGroupID: String? {
        if case .group(let id) = ui.section { id } else { nil }
    }

    /// A forum stays open once opened, because on a Mac the list is on screen the whole
    /// time and re-opening it on every visit would be busywork.
    private func binding(forChannel id: Int) -> Binding<Bool> {
        Binding(
            get: { expanded.contains(id) },
            set: { isOpen in
                if isOpen { expanded.insert(id) } else { expanded.remove(id) }
            }
        )
    }

    private var feedContent: SidebarFeed.Content {
        switch ui.section {
        case .recent: .recent
        case .dms: .nothing
        case .unfiled, .group: .channels(SidebarScope(group: currentGroupID))
        case .all: .channels(.everything)
        }
    }

    /// Where a destination lives in the rail, so opening something from outside the
    /// sidebar — the quick switcher, a notification — shows it selected rather than
    /// leaving the sidebar on an unrelated group.
    private func section(for destination: AppModel.Destination) -> SidebarSection {
        MacShellView.section(for: destination, model: model)
    }

    static func section(for destination: AppModel.Destination, model: AppModel) -> SidebarSection {
        switch destination {
        case .dm:
            return .dms
        case .channel(let id):
            return model.group(containingChannel: id).map(SidebarSection.group) ?? .unfiled
        case .topic(let channelID, let name, _):
            if let promotion = model.promotedTopics.first(where: {
                $0.channelID == channelID && $0.topic == name
            }) {
                return promotion.groupID.map(SidebarSection.group) ?? .unfiled
            }
            return model.group(containingChannel: channelID).map(SidebarSection.group) ?? .unfiled
        }
    }
}

// MARK: - Rows

/// One line of the Mac sidebar. A lock rides after the name rather than as a badge on an
/// icon, which at this size collided with the icon it was meant to annotate.
struct MacSidebarRow: View {
    let title: String
    var subtitle: String?
    var symbol: String?
    var restricted = false
    var pinned = false
    var unread = 0
    var mentions = 0
    /// A topic under its forum: a size smaller and a step quieter than the channel above it.
    var nested = false
    @Environment(\.textScale) private var scale

    /// Read rows sit back in gray and an unread one lights up with a dot beside it, so
    /// what is new stands out without a column of counts.
    private var isUnread: Bool { unread > 0 }

    var body: some View {
        HStack(spacing: Self.spacing) {
            UnreadDot(visible: isUnread)
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(isUnread ? SidebarTone.unread : SidebarTone.readIcon)
                    .frame(width: 16)
            }
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(title)
                        .font(Font.scaled(nested ? .callout : .body, by: scale).weight(isUnread ? .semibold : nested ? .regular : .medium))
                        .foregroundStyle(isUnread ? SidebarTone.unread : nested ? TextTone.secondary : SidebarTone.readTitle)
                        .lineLimit(1)
                    if restricted {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(TextTone.tertiary)
                    }
                }
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.scaled(.caption, by: scale))
                        .foregroundStyle(SidebarTone.readIcon)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if pinned {
                PinMark()
            }
            // Only a mention is counted: it is addressed to you.
            if mentions > 0 {
                Badge(count: mentions, mention: true)
            }
        }
        .padding(.vertical, 1)
        .padding(.leading, nested ? Self.nestedIndent : 0)
        // A long topic is cut short at any sidebar width; hovering shows all of it.
        .help(title)
    }

    private static let nestedIndent: CGFloat = 18
    private static let spacing: CGFloat = 7
    /// Where a nested row's title starts, past the indent and the unread dot's slot.
    static let nestedTitleInset = nestedIndent + UnreadDot.size + spacing
}

struct MacDMRow: View {
    let dm: DMSummary
    @Environment(AppModel.self) private var model
    @Environment(\.textScale) private var scale

    var body: some View {
        HStack(spacing: 9) {
            SenderAvatar(
                name: model.title(forDM: dm.dmKey),
                userID: model.soleParticipant(inDM: dm.dmKey),
                size: 30
            )
            VStack(alignment: .leading, spacing: 2) {
                Text(model.title(forDM: dm.dmKey))
                    .font(Font.scaled(.body, by: scale).weight(dm.unreadCount > 0 ? .semibold : .regular))
                    .foregroundStyle(dm.unreadCount > 0 ? SidebarTone.unread : SidebarTone.readTitle)
                    .lineLimit(1)
                // The date rides with the preview, so the name has the whole line.
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(model.preview(forDM: dm) ?? " ")
                        .foregroundStyle(dm.unreadCount > 0 ? TextTone.secondary : TextTone.tertiary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if let date = dm.date {
                        ConversationTime(date: date, isUnread: dm.unreadCount > 0)
                    }
                }
                .font(.scaled(.caption, by: scale))
            }
            Spacer(minLength: 4)
            Badge(count: dm.unreadCount, mention: true)
        }
        .padding(.vertical, 2)
        .requestsNewestMessage(of: dm.date == nil ? .dm(key: dm.dmKey) : nil)
    }
}

private struct MacTopicRow: View {
    let topic: TopicSummary
    let channel: ChannelSummary
    let groupID: String?

    @Environment(AppModel.self) private var model

    var body: some View {
        MacSidebarRow(
            title: topic.name.isEmpty ? "general chat" : topic.name,
            unread: topic.unreadCount,
            nested: true
        )
        .tag(AppModel.Destination.topic(
            channelID: channel.id, name: topic.name, channelName: channel.name
        ))
        .contextMenu {
            Button("Mark as Read") {
                Task {
                    await model.markConversationRead(.topic(
                        channelID: channel.id, name: topic.name, channelName: channel.name
                    ))
                }
            }
            .disabled(topic.unreadCount == 0)
            Button("Promote to Sidebar") {
                model.promote(topic: topic.name, inChannel: channel.id, toGroup: groupID)
            }
            NotificationLevelMenu.topic(topic.name, inChannel: channel.id, model: model)
        }
    }
}

/// The topics under one forum channel, nested in the sidebar rather than pushed onto a
/// second screen. Only the most recent few: the channel's own page lists them all.
private struct MacTopicRows: View {
    let channel: ChannelSummary
    let groupID: String?

    @Environment(AppModel.self) private var model
    @State private var topics: [TopicSummary] = []
    @State private var loaded = false
    @Environment(\.textScale) private var scale

    private static let shown = 8

    var body: some View {
        Group {
            if topics.isEmpty {
                // A placeholder, not nothing: the observation hangs off this view, and a
                // `ForEach` over an empty array produces no view to hang it on — so with
                // nothing here an expanded forum never loads its own topics.
                Text(loaded ? "No topics yet" : "Loading…")
                    .font(.callout)
                    .foregroundStyle(TextTone.secondary)
                    .selectionDisabled()
            } else {
                ForEach(shownTopics) { topic in
                    MacTopicRow(topic: topic, channel: channel, groupID: groupID)
                }
                if topics.count > Self.shown {
                    Button {
                        model.destination = .channel(channel.id)
                    } label: {
                        Text("All Topics")
                            .font(.scaled(.callout, by: scale))
                            .foregroundStyle(TextTone.tertiary)
                            .padding(.leading, MacSidebarRow.nestedTitleInset)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .selectionDisabled()
                }
            }
        }
        .task(id: channel.id) { await observe() }
    }

    /// The most recent few, plus any older topic still unread. The channel's own row is
    /// general chat, so it is not listed again here.
    private var shownTopics: [TopicSummary] {
        let generalChat = channel.generalChatName
        let listed = topics.filter { $0.name != generalChat }
        return Array(listed.prefix(Self.shown))
            + listed.dropFirst(Self.shown).filter { $0.unreadCount > 0 }
    }

    private func observe() async {
        guard let writer = model.databaseWriter,
              let observation = model.topics(inChannel: channel.id)
        else { return }
        do {
            for try await rows in observation.removeDuplicates().values(in: writer) {
                topics = rows
                loaded = true
            }
        } catch {}
    }
}

// MARK: - Footer

/// Who is signed in and whether the connection is live, with the account's actions, at
/// the bottom of the sidebar.
struct MacSidebarFooter: View {
    @Environment(MacUIState.self) private var ui

    private static let horizontalPadding: CGFloat = 12
    private static let verticalPadding: CGFloat = 10

    var body: some View {
        Menu {
            Button("Mark All as Read…") { ui.confirmingMarkAllRead = true }
            Divider()
            Button("Hidden Channels…") { ui.showingHidden = true }
            SettingsLink { Text("Settings…") }
            Divider()
            Button("Sign Out…") { ui.confirmingSignOut = true }
        } label: {
            HStack {
                AccountSummary()
                Spacer(minLength: 4)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption)
                    .foregroundStyle(TextTone.tertiary)
            }
            .contentShape(.rect)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .help("Account and settings")
        .padding(.horizontal, Self.horizontalPadding)
        .padding(.vertical, Self.verticalPadding)
    }
}

// MARK: - Rail

/// Recent, direct messages, the groups, then whatever is unfiled, inside the sidebar's
/// glass. New groups and All Channels live in the list header's menu.
struct MacRail: View {
    @Environment(AppModel.self) private var model
    @Environment(MacUIState.self) private var ui
    @State private var dropTarget: String?
    @AppStorage(MacSidebarSettings.showsRecentKey) private var showsRecent = true

    static let width: CGFloat = 64
    private static let bubbleSize = iconSize
    private static let dropOutlineWidth: CGFloat = 2
    private static let dividerWidth: CGFloat = 24
    /// The highlight around each icon already separates them.
    private static let itemSpacing: CGFloat = 2

    var body: some View {
        ScrollView {
            VStack(spacing: Self.itemSpacing) {
                if showsRecent {
                    railButton(
                        active: ui.section == .recent,
                        unread: model.dms.contains { $0.unreadCount > 0 }
                            || model.groups.contains { $0.unreadCount > 0 }
                            || model.unfiledHasUnread,
                        // Counted on the rows that own them, not again here.
                        mentions: 0
                    ) {
                        ui.section = .recent
                    } label: {
                        MacRailIcon(systemImage: "clock.fill", active: ui.section == .recent)
                    }
                    .help("Recent  ⌘0")
                    .contextMenu {
                        Button("Mark All as Read…") { ui.confirmingMarkAllRead = true }
                    }
                }

                railButton(
                    active: ui.section == .dms,
                    unread: model.dms.contains { $0.unreadCount > 0 },
                    // Every direct message is addressed to you, so each unread one counts.
                    mentions: model.dms.reduce(0) { $0 + $1.unreadCount }
                ) {
                    ui.section = .dms
                } label: {
                    MacRailIcon(systemImage: "bubble.left.and.bubble.right.fill", active: ui.section == .dms)
                }
                .help("Direct Messages  ⌘1")

                ForEach(unreadDMs) { dm in dmBubble(dm) }

                Divider().frame(width: Self.dividerWidth)

                ForEach(Array(model.groups.enumerated()), id: \.element.id) { index, group in
                    railButton(
                        active: ui.section == .group(group.id),
                        unread: group.unreadCount > 0,
                        mentions: group.mentionCount,
                        count: group.unreadCount
                    ) {
                        ui.section = .group(group.id)
                    } label: {
                        MacGroupAvatar(name: group.name, icon: group.icon, size: Self.iconSize)
                    }
                    .help(index < 7 ? "\(group.name)  ⌘\(index + 3)" : group.name)
                    .draggable(group.id) {
                        MacGroupAvatar(name: group.name, icon: group.icon, size: Self.iconSize)
                    }
                    .dropDestination(for: String.self) { ids, _ in
                        guard let id = ids.first else { return false }
                        model.moveGroup(id, onto: group.id)
                        return true
                    } isTargeted: { targeted in
                        if targeted {
                            dropTarget = group.id
                        } else if dropTarget == group.id {
                            dropTarget = nil
                        }
                    }
                    .overlay {
                        if dropTarget == group.id {
                            RoundedRectangle(cornerRadius: Self.highlightCornerRadius)
                                .stroke(Color.accentColor, lineWidth: Self.dropOutlineWidth)
                                .frame(width: Self.highlightSize, height: Self.highlightSize)
                        }
                    }
                    .contextMenu {
                        Button("Edit Group…") { ui.editingGroup = MacUIState.GroupBox(id: group.id) }
                        NotificationLevelMenu.group(group.id, model: model)
                        Button("Delete Group", role: .destructive) {
                            if ui.section == .group(group.id) { ui.section = .unfiled }
                            model.deleteGroup(id: group.id)
                        }
                    }
                }

                if !model.groups.isEmpty { Divider().frame(width: Self.dividerWidth) }

                railButton(
                    active: ui.section == .unfiled,
                    unread: model.unfiledHasUnread,
                    mentions: model.unfiledMentionCount
                ) {
                    ui.section = .unfiled
                } label: {
                    MacRailIcon(systemImage: "number", active: ui.section == .unfiled)
                }
                .help((model.groups.isEmpty ? "Channels" : "Unfiled Channels") + "  ⌘2")
            }
            .padding(.vertical, Self.verticalPadding)
            .frame(maxWidth: .infinity)
        }
        // The scroll view clips to its content, and a badge hangs off the corner of a
        // button on purpose; without this the count is cut in half.
        .scrollClipDisabled()
        .frame(width: Self.width)
        .scrollIndicators(.never)
    }

    private var unreadDMs: [DMSummary] {
        model.dms.filter { $0.unreadCount > 0 }
    }

    /// An unread conversation's own face on the rail, one click from being answered.
    private func dmBubble(_ dm: DMSummary) -> some View {
        let title = model.title(forDM: dm.dmKey)
        return railButton(active: false, unread: true, mentions: dm.unreadCount) {
            model.destination = .dm(dm.dmKey)
            ui.section = .dms
        } label: {
            SenderAvatar(
                name: title,
                userID: model.soleParticipant(inDM: dm.dmKey),
                size: Self.bubbleSize
            )
        }
        .help(title)
        .contextMenu {
            Button("Mark as Read") {
                Task { await model.markConversationRead(.dm(key: dm.dmKey)) }
            }
        }
    }

    /// The selected item sits on a soft highlight, the way a selected sidebar row does.
    /// A badge counts mentions in red and other unread messages in grey; a section that
    /// cannot count its unread messages shows a grey dot.
    private func railButton<Face: View>(
        active: Bool,
        unread: Bool,
        mentions: Int,
        count: Int = 0,
        action: @escaping () -> Void,
        @ViewBuilder label: () -> Face
    ) -> some View {
        Button(action: action) {
            label()
                .frame(width: Self.iconSize, height: Self.iconSize)
                .overlay(alignment: .topTrailing) {
                    RailBadge(mentions: mentions, count: count, unread: unread)
                        .offset(x: Self.badgeOffset, y: -Self.badgeOffset)
                }
                .frame(width: Self.highlightSize, height: Self.highlightSize)
                .background(
                    Color.primary.opacity(active ? Self.highlightOpacity : 0),
                    in: RoundedRectangle(cornerRadius: Self.highlightCornerRadius)
                )
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .animation(.snappy(duration: Self.animationDuration), value: active)
    }

    static let iconSize: CGFloat = 40
    private static let highlightSize: CGFloat = 50
    private static let highlightCornerRadius: CGFloat = 12
    private static let highlightOpacity = 0.12
    private static let badgeOffset: CGFloat = 5
    private static let verticalPadding: CGFloat = 8
    private static let animationDuration = 0.15
}

private struct RailBadge: View {
    let mentions: Int
    let count: Int
    let unread: Bool

    private static let maxShown = 99
    private static let dotSize: CGFloat = 8
    private static let fontSize: CGFloat = 9
    private static let horizontalPadding: CGFloat = 4
    private static let verticalPadding: CGFloat = 1

    var body: some View {
        if mentions > 0 {
            label(mentions, fill: .red)
        } else if count > 0 {
            label(count, fill: .gray)
        } else if unread {
            Circle().fill(.gray).frame(width: Self.dotSize, height: Self.dotSize)
        }
    }

    private func label(_ value: Int, fill: Color) -> some View {
        Text(value > Self.maxShown ? "\(Self.maxShown)+" : "\(value)")
            .font(.system(size: Self.fontSize, weight: .bold))
            .monospacedDigit()
            .foregroundStyle(.white)
            .padding(.horizontal, Self.horizontalPadding)
            .padding(.vertical, Self.verticalPadding)
            .background(fill, in: Capsule())
            .fixedSize()
    }
}

/// One fixed rounded square for every rail item, so selection never changes an icon's shape.
private enum RailIconShape {
    static let cornerRatio: CGFloat = 0.28

    static func shape(size: CGFloat) -> RoundedRectangle {
        RoundedRectangle(cornerRadius: size * cornerRatio)
    }
}

struct MacRailIcon: View {
    let systemImage: String
    var active = false

    private static let glyphSize: CGFloat = 17

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: Self.glyphSize, weight: .medium))
            .foregroundStyle(active ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
            .frame(width: MacRail.iconSize, height: MacRail.iconSize)
            .background(.quaternary, in: RailIconShape.shape(size: MacRail.iconSize))
    }
}

/// A group's mark: its icon, or its initials when it has none.
struct MacGroupAvatar: View {
    let name: String
    let icon: Data?
    var size: CGFloat = MacRail.iconSize

    private static let initialsScale: CGFloat = 0.36

    var body: some View {
        Group {
            if let icon, let image = Platform.image(from: icon) {
                image.resizable().scaledToFill()
            } else {
                Text(initials)
                    .font(.system(size: size * Self.initialsScale, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.quaternary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RailIconShape.shape(size: size))
    }

    private var initials: String {
        let words = name.split(separator: " ").prefix(2)
        let letters = words.compactMap(\.first).map(String.init)
        return letters.isEmpty ? "?" : letters.joined().uppercased()
    }
}

/// A sidebar section's heading, a step brighter than the system's: on the dark sidebar
/// surface the stock grey all but disappears.
private struct MacSidebarHeader: View {
    let title: String
    @Environment(\.textScale) private var scale

    var body: some View {
        Text(title)
            .font(Font.scaled(.subheadline, by: scale).weight(.semibold))
            .foregroundStyle(TextTone.secondary)
    }
}
