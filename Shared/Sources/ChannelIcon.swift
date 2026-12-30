import SwiftUI

struct ChannelIcon: View {
    let isForum: Bool
    var restricted = false
    var size: CGFloat = 15
    var cutout: Color = Platform.grey(light: 0.95, dark: 0.11)
    /// A topic promoted to sit among the channels: one conversation, not a channel.
    var isTopic = false

    private var symbol: String {
        if isTopic { return "text.bubble" }
        return isForum ? "bubble.left.and.text.bubble.right" : "number"
    }

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size))
            .overlay(alignment: .topTrailing) {
                if restricted {
                    Image(systemName: "lock.fill")
                        .font(.system(size: size * 0.5, weight: .bold))
                        .padding(size * 0.14)
                        .background(cutout, in: Circle())
                        .offset(x: size * 0.34, y: -size * 0.2)
                }
            }
    }
}

/// Says a channel is private. Sits after the name, where it cannot collide with the icon.
struct LockMark: View {
    var body: some View {
        Image(systemName: "lock.fill")
            .font(.caption2.weight(.medium))
            .foregroundStyle(TextTone.secondary)
            .accessibilityLabel("Private")
    }
}
