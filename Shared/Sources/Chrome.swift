import ZuluSync
import SwiftUI

struct EmptyStateView: View {
    let text: String
    var body: some View {
        VStack {
            Spacer()
            Text(text).foregroundStyle(TextTone.secondary).multilineTextAlignment(.center).padding()
            Spacer()
        }
        .navigationTitle("Zulu")
        .inlineNavigationTitle()
    }
}


struct SyncDot: View {
    let status: SyncStatus

    private static let size: CGFloat = 7

    private var tint: Color {
        switch status {
        case .live: .green
        case .connecting: .orange
        case .failed: .red
        case .idle: .gray
        }
    }

    var body: some View {
        Circle()
            .fill(tint)
            .frame(width: Self.size, height: Self.size)
            .help(label)
    }

    private var label: String {
        switch status {
        case .live: "Connected"
        case .connecting: "Connecting"
        case .failed(let message): message
        case .idle: "Not connected"
        }
    }
}

/// Who is signed in and whether the connection is live: the Mac sidebar's footer and the
/// top of the phone's Settings.
struct AccountSummary: View {
    var avatarSize: CGFloat = 26
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 8) {
            SenderAvatar(name: name, userID: model.selfUserID, size: avatarSize)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.callout.weight(.medium)).lineLimit(1)
                HStack(spacing: 4) {
                    SyncDot(status: model.status)
                    Text(statusLabel).font(.caption).foregroundStyle(TextTone.secondary).lineLimit(1)
                }
            }
        }
    }

    private var name: String {
        model.selfUserID.flatMap { model.users[$0]?.fullName } ?? model.account?.email ?? "You"
    }

    private var statusLabel: String {
        switch model.status {
        case .live: model.account?.realmURL.host() ?? "Connected"
        case .connecting: "Connecting…"
        case .failed(let message): message
        case .idle: "Not connected"
        }
    }
}

struct Badge: View {
    let count: Int
    var mention = false

    /// Grows with the numerals, so a badge stays wider than tall at large text sizes.
    @ScaledMetric(relativeTo: .caption2) private var horizontalPadding: CGFloat = 6

    var body: some View {
        if count > 0 {
            Text(count > 99 ? "99+" : "\(count)")
                .font(.caption2.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .padding(.horizontal, horizontalPadding)
                .padding(.vertical, 2)
                .background(mention ? Color.red : Color.secondary, in: Capsule())
        }
    }
}

/// How many messages wait in an unread conversation, in the accent colour its unread mark
/// uses. A mention takes the red `Badge` instead.
struct UnreadCount: View {
    let count: Int

    var body: some View {
        Text(count > 99 ? "99+" : "\(count)")
            .font(.caption2.weight(.bold))
            .monospacedDigit()
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.accentColor, in: Capsule())
    }
}

/// Says why a channel sits above the others: it is pinned to the top.
struct PinMark: View {
    var body: some View {
        Image(systemName: "pin.fill")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(TextTone.secondary)
            .rotationEffect(.degrees(45))
            .imageScale(.small)
            .accessibilityLabel("Pinned")
    }
}

/// The small mark beside an unread sidebar row. Its slot is always there, so rows line up
/// whether or not they have one.
struct UnreadDot: View {
    let visible: Bool
    /// The phone's channel list scales it with Dynamic Type; the Mac keeps it fixed.
    var diameter = UnreadDot.size

    static let size: CGFloat = 7

    var body: some View {
        Circle()
            .fill(SidebarTone.unread)
            .frame(width: diameter, height: diameter)
            .opacity(visible ? 1 : 0)
    }
}
