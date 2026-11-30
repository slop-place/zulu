import SwiftUI
import ZuluStore

/// The app's shell: a tab bar over a split view, which sits the list beside the
/// conversation when there is room and pushes one onto the other when there is not.
///
/// Each tab keeps its own conversation, the way each mailbox in Mail keeps its own
/// message: switching to Direct Messages and back finds the channel conversation where it
/// was left.
///
/// Groups do not get tabs of their own, so the bar stays the same size however many there
/// are. The Channels tab pages between them instead.
struct NativeShellView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    enum ShellTab: Hashable {
        case recent
        case dms
        case channels
        case settings
    }

    /// Empty until a page is picked, so the tab opens on the first group rather than on everything.
    @AppStorage("shell.channelsPage") private var storedPage = ""

    @AppStorage(RecentSettings.showsKey) private var showsRecent = true
    @State private var selection: ShellTab = .channels
    /// The conversation each tab was last showing.
    @State private var opened: [ShellTab: AppModel.Destination] = [:]
    /// Closed, whether each tab is showing its list or its conversation.
    @State private var compactColumns: [ShellTab: NavigationSplitViewColumn] = [:]
    /// Topics opened from a channel's topic list, on top of the tab's conversation.
    @State private var paths: [ShellTab: [ConversationView.Source]] = [:]

    @State private var showingReorderChannels = false
    @State private var showingNewMessage = false
    @State private var reorderingGroups = false
    @State private var editingGroup: String?
    @State private var creatingGroup = false
    @State private var newGroupName = ""
    @State private var confirmingMarkAllRead = false
    @State private var deletingGroup: ChannelGroupSummary?

    /// The page the Channels tab shows, falling back to the first one when its group has
    /// been deleted.
    private var currentPage: ChannelsPage {
        let pages = model.channelsPages
        if let stored = ChannelsPage(rawValue: storedPage), stored == .all || pages.contains(stored) { return stored }
        return pages.first ?? .all
    }

    private var currentGroup: ChannelGroupSummary? {
        guard case .group(let id) = currentPage else { return nil }
        return model.groups.first { $0.id == id }
    }

    /// The tab whose conversation is on screen, or nil while Settings is up.
    private var conversationTab: ShellTab? {
        selection == .settings ? nil : selection
    }

    var body: some View {
        tabs
            .onAppear {
                // Whatever was open when the app last closed, in the tab it opens on.
                if let destination = model.destination, let tab = conversationTab, opened[tab] == nil {
                    opened[tab] = destination
                    compactColumns[tab] = .detail
                }
                syncDestination()
            }
            // The model's destination is the conversation on screen, so a notification for
            // one the list is covering still opens it.
            .onChange(of: conversationTab) { syncDestination() }
            .onChange(of: compactColumns) { syncDestination() }
            .onChange(of: horizontalSizeClass) { syncDestination() }
    }

    private var tabs: some View {
        TabView(selection: $selection) {
            if showsRecent {
                Tab("Recent", systemImage: "clock", value: ShellTab.recent) {
                    split(.recent) { sectionList(.recent, in: .recent) }
                }
                .contextMenu {
                    Button("Mark all as read…", systemImage: "checkmark.circle") { confirmingMarkAllRead = true }
                }
            }

            Tab("DMs", systemImage: "bubble.left.and.bubble.right", value: ShellTab.dms) {
                split(.dms) { sectionList(.dms, in: .dms) }
            }
            // Every direct message is addressed to you, so each unread one counts.
            .badge(model.dms.reduce(0) { $0 + $1.unreadCount })

            Tab("Channels", systemImage: "number", value: ShellTab.channels) {
                split(.channels) {
                    ChannelsPager(
                        page: Binding(get: { currentPage }, set: { show($0) }),
                        open: { open($0, in: .channels) },
                        showingReorder: $showingReorderChannels
                    )
                }
            }
            .badge(model.allChannels.reduce(0) { $0 + $1.mentionCount })

            Tab("Settings", systemImage: "gearshape", value: ShellTab.settings) {
                SettingsView()
            }
        }
        // Opened from outside the list: a tapped notification, a link, "All topics".
        .onChange(of: model.destination) { _, destination in
            guard let destination else { return }
            let tab = conversationTab ?? (showsRecent ? .recent : .channels)
            if conversationTab == nil { selection = tab }
            guard opened[tab] != destination else { return }
            paths[tab] = []
            opened[tab] = destination
            compactColumns[tab] = .detail
        }
        .confirmationDialog(
            "Delete “\(deletingGroup?.name ?? "")”?",
            isPresented: Binding(get: { deletingGroup != nil }, set: { if !$0 { deletingGroup = nil } }),
            titleVisibility: .visible,
            presenting: deletingGroup
        ) { group in
            Button("Delete Group", role: .destructive) { model.deleteGroup(id: group.id) }
        } message: { _ in
            Text("Its channels are kept. Nothing changes on the server.")
        }
        .onChange(of: showsRecent) { _, shows in
            if !shows, selection == .recent { selection = .channels }
        }
        .onChange(of: model.pendingGroupToEdit) { _, id in
            guard let id else { return }
            editingGroup = id
            show(.group(id))
            selection = .channels
            model.pendingGroupToEdit = nil
        }
        .sheet(isPresented: $showingNewMessage) {
            NewMessageView { open(.dm($0), in: .dms) }
        }
        .sheet(isPresented: $reorderingGroups) { ReorderGroupsView(groups: model.groups) }
        .sheet(item: Binding(get: { editingGroup.map(IdentifiedGroup.init) },
                             set: { editingGroup = $0?.id })) { group in
            GroupEditor(groupID: group.id)
        }
        .alert("New group", isPresented: $creatingGroup) {
            TextField("Name", text: $newGroupName)
            Button("Cancel", role: .cancel) {}
            Button("Create") {
                let name = newGroupName.trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty else { return }
                model.createGroup(named: name)
            }
        } message: {
            Text("Group channels however you like. Groups stay on your devices — Zulip has no idea they exist.")
        }
        .confirmationDialog(
            "Mark every message as read?",
            isPresented: $confirmingMarkAllRead,
            titleVisibility: .visible
        ) {
            Button("Mark All as Read", role: .destructive) {
                Task { await model.markAllRead() }
            }
        } message: {
            Text("Every channel, topic and direct message, here and on the server. This can't be undone.")
        }
    }

    private func sectionList(_ section: ShellSection, in tab: ShellTab) -> some View {
        SectionList(section: section, open: { open($0, in: tab) }, showingReorder: $showingReorderChannels)
    }

    /// One tab: its list, and the conversation it has open.
    private func split<List: View>(_ tab: ShellTab, @ViewBuilder list: () -> List) -> some View {
        NavigationSplitView(preferredCompactColumn: compactColumn(for: tab)) {
            list()
                .navigationTitle(title(of: tab))
                .navigationSubtitle(syncSubtitle)
                // The large title on the row the bar's buttons sit on, rather than a row of its
                // own below them, which left a band of nothing above every list.
                .toolbarTitleDisplayMode(.inlineLarge)
                .toolbar { listMenu(for: tab) }
        } detail: {
            // One stack for the tab's whole life, with only the conversation in it
            // replaced. A new stack per conversation was laid out once as if the sidebar
            // were not there, and every message jumped sideways on its first frame.
            NavigationStack(path: path(for: tab)) {
                DestinationView(
                    destination: opened[tab],
                    prompt: tab == .dms ? "Pick a conversation to start reading." : "Pick a channel to start reading."
                )
                .navigationDestination(for: ConversationView.Source.self) { source in
                    ConversationView(source: source)
                }
            }
            .modifier(MeasuresPageSideInsets())
            .environment(\.isCoveredByList, coversWithList(tab))
            .environment(\.hasScreenToItself, conversationCoversList(in: tab))
            // Closed, a conversation has the screen to itself: the tabs belong to the
            // list it was opened from, and are a back swipe away. Only while it shows:
            // the collapsed split view carries the detail's bars onto the list as well.
            .toolbar(conversationCoversList(in: tab) ? .hidden : .automatic, for: .tabBar)
        }
    }

    /// Closed, with the list on screen over the conversation behind it.
    private func coversWithList(_ tab: ShellTab) -> Bool {
        horizontalSizeClass == .compact && compactColumns[tab] != .detail
    }

    private func syncDestination() {
        let showing = conversationTab.flatMap { coversWithList($0) ? nil : opened[$0] }
        if model.destination != showing { model.destination = showing }
    }

    private func conversationCoversList(in tab: ShellTab) -> Bool {
        horizontalSizeClass == .compact && compactColumns[tab] == .detail && opened[tab] != nil
    }

    private func title(of tab: ShellTab) -> String {
        switch tab {
        case .recent: model.title(of: .recent)
        case .dms: model.title(of: .dms)
        case .settings: "Settings"
        case .channels:
            // Beside groups, the channels in none of them are the leftovers, not all of them.
            currentPage == .unfiled && !model.groups.isEmpty ? "Ungrouped" : model.title(of: currentPage.section)
        }
    }

    private func path(for tab: ShellTab) -> Binding<[ConversationView.Source]> {
        Binding(
            get: { paths[tab] ?? [] },
            set: { paths[tab] = $0 }
        )
    }

    private func compactColumn(for tab: ShellTab) -> Binding<NavigationSplitViewColumn> {
        Binding(
            get: { compactColumns[tab] ?? .sidebar },
            set: { compactColumns[tab] = $0 }
        )
    }

    private func show(_ page: ChannelsPage) {
        storedPage = page.rawValue
    }

    /// A conversation opened, or a topic opened from a channel's list, starts the stack
    /// over rather than pushing onto whatever was there.
    private func open(_ destination: AppModel.Destination, in tab: ShellTab) {
        paths[tab] = []
        opened[tab] = destination
        compactColumns[tab] = .detail
        model.destination = destination
    }

    /// Said only when it is not live, the way Mail says it is checking for mail.
    private var syncSubtitle: String {
        switch model.status {
        case .live: ""
        case .connecting: "Connecting…"
        case .failed: "Offline"
        case .idle: "Not connected"
        }
    }

    @ToolbarContentBuilder
    private func listMenu(for tab: ShellTab) -> some ToolbarContent {
        if tab == .dms {
            ToolbarItem(placement: .topBarTrailing) {
                Button("New message", systemImage: "square.and.pencil") { showingNewMessage = true }
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            MessageSearchButton(destination: nil) { open($0, in: tab) }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu("More", systemImage: "ellipsis") {
                if tab == .channels { channelsMenu }
                Button("Mark all as read…", systemImage: "checkmark.circle") { confirmingMarkAllRead = true }
            }
        }
    }

    @ViewBuilder
    private var channelsMenu: some View {
        Toggle("All Channels", systemImage: "square.grid.2x2", isOn: Binding(
            get: { currentPage == .all },
            set: { show($0 ? .all : (model.channelsPages.first ?? .all)) }
        ))
        Section {
            if let group = currentGroup {
                Button("Edit “\(group.name)”…", systemImage: "pencil") { editingGroup = group.id }
            }
            Button("New group…", systemImage: "folder.badge.plus") {
                newGroupName = ""
                creatingGroup = true
            }
            Button("Reorder channels", systemImage: "arrow.up.arrow.down") { showingReorderChannels = true }
            Button("Reorder groups", systemImage: "arrow.up.arrow.down.square") { reorderingGroups = true }
                .disabled(model.groups.count < 2)
            if let group = currentGroup {
                Button("Delete “\(group.name)”…", systemImage: "trash", role: .destructive) {
                    deletingGroup = group
                }
            }
        }
    }

    /// `sheet(item:)` needs something Identifiable, and a bare String is not.
    private struct IdentifiedGroup: Identifiable {
        let id: String
    }
}

extension EnvironmentValues {
    /// True while a closed foldable shows the list in front of this conversation, whose
    /// toolbar items would otherwise show over the list.
    @Entry var isCoveredByList = false
}
