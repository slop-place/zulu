import AppKit
import Combine
import SwiftUI
import ZuluStore

@main
struct ZuluMacApp: App {
    @State private var model = AppModel()
    @State private var ui = MacUIState()
    @State private var notifier = MacNotifier()
    @State private var dockBadge = DockBadgeUpdater()
    @State private var updater = MacUpdater()
    @NSApplicationDelegateAdaptor private var appDelegate: ZuluMacAppDelegate

    var body: some Scene {
        // One window, not a group: a chat client with two identical windows open is a
        // question ("which one is live?") with no good answer.
        Window("Zulu", id: "main") {
            MacRootView()
                .containerBackground(MacSurface.content, for: .window)
                .environment(model)
                .environment(ui)
                .task {
                    notifier.attach(model: model, ui: ui)
                    dockBadge.attach(model: model)
                    await model.bootstrap()
                }
                .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)) { _ in
                    Task { await model.wakeSync() }
                }
                .frame(minWidth: 880, minHeight: 540)
        }
        .windowToolbarStyle(.unified)
        .defaultSize(width: 1180, height: 760)
        .commands { MacCommands(model: model, ui: ui, updater: updater) }

        Settings {
            MacSettingsView()
                .environment(model)
                .environment(ui)
        }
    }
}

/// Closing the window leaves Zulu running, so the event queue keeps delivering
/// notifications. Clicking the Dock icon brings the window back.
final class ZuluMacAppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

struct MacRootView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(TextScale.storageKey) private var textScale = TextScale.standard

    var body: some View {
        switch model.phase {
        case .loading:
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        case .signedOut:
            MacSignInView()
        case .signedIn:
            MacShellView()
                .attachmentPreviews()
                .environment(\.textScale, CGFloat(textScale))
        }
    }
}

/// Which part of the sidebar is showing. Lives outside the shell so a menu command can
/// switch it.
enum SidebarSection: Equatable, Hashable {
    /// Every conversation that moved lately, newest first, for catching up.
    case recent
    case dms
    case group(String)
    /// Channels no group has claimed, so filing is optional rather than required.
    case unfiled
    /// Every channel, each group as its own section.
    case all

    private static let groupPrefix = "group:"

    /// Lists conversations that live in other sections, so opening one does not move the sidebar.
    var spansSections: Bool { self == .recent || self == .all }

    var storageKey: String {
        switch self {
        case .recent: "recent"
        case .dms: "dms"
        case .unfiled: "unfiled"
        case .all: "all"
        case .group(let id): Self.groupPrefix + id
        }
    }
}

/// The system's text background: #1e1e1e in dark mode, so the glass sidebar and toolbar
/// separate from the conversation without drawn lines.
enum MacSurface {
    static let content = Color(nsColor: .textBackgroundColor)
}

/// What the sidebar shows, chosen in Settings.
enum MacSidebarSettings {
    static let showsRecentKey = RecentSettings.showsKey
    static let pinsUnreadDMsKey = "sidebar.pinsUnreadDirectMessages"
}

/// How the sidebar is laid out, chosen in Settings.
enum MacSidebarLayout: String, CaseIterable, Identifiable {
    /// The groups as icons on a rail beside one list.
    case rail
    /// The sections in a sidebar of their own beside the list, as on the foldable.
    case sections

    static let storageKey = "sidebar.layout"
    static let standard = MacSidebarLayout.rail

    var id: Self { self }

    var title: String {
        switch self {
        case .rail: "Rail"
        case .sections: "Sections"
        }
    }
}

/// Everything the menu bar and the shell have to agree on: which sheets are up, which
/// section is showing, and the requests a command makes of whatever view is in front.
///
/// Commands live outside the view tree and cannot reach into a view's state, so the
/// state they need to touch lives here, where both sides can see it.
@MainActor
@Observable
final class MacUIState {
    var section: SidebarSection = .unfiled

    var showingQuickSwitcher = false
    var messageSearch: MessageSearchRequest?
    var showingNewMessage = false
    var showingNewGroup = false
    var showingHidden = false
    var confirmingSignOut = false
    var confirmingMarkAllRead = false
    /// The message whose deletion is being confirmed. Asked for by a row, shown by the
    /// conversation, so a conversation carries one dialog rather than one per message.
    var confirmingDeleteOf: MessageRecord?
    var newTopicChannel: ChannelSummaryBox?
    var mutedTopicsChannel: ChannelSummaryBox?
    var editingGroup: GroupBox?

    /// Counters rather than booleans: a request is an event, and firing the same one
    /// twice in a row still has to fire twice.
    var composerFocusRequests = 0
    var markReadRequests = 0

    func requestComposerFocus() { composerFocusRequests += 1 }
    func requestMarkRead() { markReadRequests += 1 }

    private static let sectionDestinationsKey = "com.bwees.zulu.sectionDestinations"

    /// The chat last open in each section, so switching sections picks up where that
    /// section was left.
    private var sectionDestinations: [String: [String: String]] =
        UserDefaults.standard.dictionary(forKey: sectionDestinationsKey) as? [String: [String: String]] ?? [:]

    func lastDestination(in section: SidebarSection) -> AppModel.Destination? {
        sectionDestinations[section.storageKey].flatMap(AppModel.Destination.init(encoded:))
    }

    func remember(_ destination: AppModel.Destination, in section: SidebarSection) {
        sectionDestinations[section.storageKey] = destination.encoded
        UserDefaults.standard.set(sectionDestinations, forKey: Self.sectionDestinationsKey)
    }

    func forgetSectionDestinations() {
        sectionDestinations = [:]
        UserDefaults.standard.removeObject(forKey: Self.sectionDestinationsKey)
    }

    /// `sheet(item:)` needs something Identifiable, and a bare String is not.
    struct GroupBox: Identifiable {
        let id: String
    }

    /// A search opened on `origin`, or on everything when it is nil.
    struct MessageSearchRequest: Identifiable {
        let id = UUID()
        let origin: AppModel.Destination?
    }
}

/// Wraps a channel summary for `sheet(item:)`, keeping the summary's own identity.
struct ChannelSummaryBox: Identifiable {
    let channel: ChannelSummary
    var id: Int { channel.id }
}
