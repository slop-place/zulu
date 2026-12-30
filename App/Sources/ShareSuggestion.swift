import Intents
import SwiftUI
import ZuluShare

/// A conversation in the row of people at the top of the system share sheet. iOS picks
/// them from the messages an app says it sent.
@MainActor
enum ShareSuggestion {
    private static let pictureSize: CGFloat = 120

    static func donate(_ target: ShareTarget, picture: UIImage?) {
        let name = [target.title, target.subtitle].compactMap { $0 }.joined(separator: " · ")
        let intent = INSendMessageIntent(
            recipients: nil, outgoingMessageType: .outgoingMessageText, content: nil,
            speakableGroupName: INSpeakableString(spokenPhrase: name), conversationIdentifier: target.id,
            serviceName: nil, sender: nil, attachments: nil
        )
        let picture = picture ?? ImageRenderer(content: Avatar(name: target.title, size: pictureSize)).uiImage
        if let data = picture?.pngData() {
            intent.setImage(INImage(imageData: data), forParameterNamed: \.speakableGroupName)
        }
        let interaction = INInteraction(intent: intent, response: nil)
        interaction.direction = .outgoing
        interaction.donate()
    }

    static func place(in intent: INIntent?) -> SharePlace? {
        (intent as? INSendMessageIntent)?.conversationIdentifier.flatMap(SharePlace.init(rawValue:))
    }
}
