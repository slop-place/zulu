import SwiftUI

/// How sidebar rows are drawn. Unread is solid black or white rather than `.primary`,
/// which the Mac sidebar tints gray and left unread rows no brighter than read ones.
enum SidebarTone {
    static let unread = Platform.dynamic(light: .black, dark: .white)
    static let readTitle = Platform.dynamic(
        light: Platform.label.withAlphaComponent(0.7), dark: .white.withAlphaComponent(0.86)
    )
    static let readIcon = Platform.dynamic(
        light: Platform.label.withAlphaComponent(0.5), dark: .white.withAlphaComponent(0.58)
    )
    /// A read topic, a step under its channel. Darker than the system's secondary grey in
    /// light mode, which read as disabled on white.
    static let readTopic = Platform.dynamic(
        light: Platform.label.withAlphaComponent(0.62), dark: .white.withAlphaComponent(0.74)
    )
    /// The line a forum's topics hang from. The system's quaternary grey all but vanished
    /// on white.
    static let thread = Platform.dynamic(
        light: Platform.label.withAlphaComponent(0.22), dark: .white.withAlphaComponent(0.2)
    )
}

/// The system's grey text is tuned for a grey window. On a black one it reads as dark
/// grey, so in dark mode every supporting line is a step brighter; light mode keeps the
/// system's own roles.
enum TextTone {
    /// Message text sits a step below the sender's name, so the name anchors each group.
    static let body = Platform.dynamic(light: Platform.label, dark: .white.withAlphaComponent(0.88))
    static let secondary = Platform.dynamic(light: Platform.secondaryLabel, dark: .white.withAlphaComponent(0.74))
    static let tertiary = Platform.dynamic(light: Platform.tertiaryLabel, dark: .white.withAlphaComponent(0.66))
}
