import GRDB
import SwiftUI
import ZuluStore

/// A channel renders as a topic list or as flat chat, decided by how its traffic is
/// actually spread, or by the reader's choice. A chat room opens on the topic its
/// traffic is in, as on the Mac, and stays on it while a message is being written there.
struct ChannelView: View {
    let channel: ChannelSummary
    @Environment(AppModel.self) private var model
    @Environment(\.isCoveredByList) private var isCoveredByList

    /// Newest first.
    @State private var topics: [TopicSummary] = []
    @State private var composing: ConversationView.Source?

    private var newest: ConversationView.Source? {
        guard !channel.rendersAsForum, let topic = topics.first else { return nil }
        return .topic(channelID: channel.id, name: topic.name, channelName: channel.name)
    }

    var body: some View {
        Group {
            if let source = isCoveredByList ? newest : composing ?? newest {
                ConversationView(source: source, onShowAllTopics: { composing = nil }).id(source)
            } else if channel.rendersAsForum {
                topicList
            } else {
                EmptyStateView(text: "Nothing in #\(channel.name) yet.")
            }
        }
        .onPreferenceChange(ComposingKey.self) { composing = $0 }
        .task(id: channel.id) { await observeTopics() }
    }

    private var topicList: some View {
        List {
            ForEach(topics) { topic in
                NavigationLink(value: ConversationView.Source.topic(
                    channelID: channel.id, name: topic.name, channelName: channel.name
                )) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Circle()
                            .fill(topic.unreadCount > 0 ? Color.accentColor : .clear)
                            .frame(width: 8, height: 8)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text(topic.name.isEmpty ? "general chat" : topic.name)
                                    .font(.body.weight(topic.unreadCount > 0 ? .semibold : .regular))
                                    .foregroundStyle(topic.unreadCount > 0 ? SidebarTone.unread : Color.primary)
                                    .lineLimit(2)
                                Spacer(minLength: 4)
                                if let date = topic.date {
                                    ConversationTime(date: date, isUnread: topic.unreadCount > 0).font(.footnote)
                                }
                            }
                            HStack(spacing: 4) {
                                // Held open while the sender is fetched, so the row does not
                                // grow under a finger about to tap the one below.
                                Text(topic.lastSender ?? " ")
                                    .font(.footnote).foregroundStyle(TextTone.secondary).lineLimit(1)
                                Spacer(minLength: 4)
                                if topic.unreadCount > 0 {
                                    UnreadCount(count: topic.unreadCount)
                                }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
                .requestsNewestMessage(of: topic.date == nil ? .topic(
                    channelID: channel.id, name: topic.name, channelName: channel.name
                ) : nil)
                .contextMenu {
                    OpenInNewWindowButton(source: .topic(
                        channelID: channel.id, name: topic.name, channelName: channel.name
                    ))
                    Button("Promote to sidebar", systemImage: "arrow.up.left") {
                        model.promote(topic: topic.name, inChannel: channel.id)
                    }
                    NotificationLevelMenu.topic(topic.name, inChannel: channel.id, model: model)
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("#\(channel.name)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { NewTopicButton(channel: channel) }
            ToolbarItem(placement: .topBarTrailing) { MessageSearchButton(destination: .channel(channel.id)) }
        }
        .refreshable { await model.refreshTopics() }
    }

    private func observeTopics() async {
        guard let writer = model.databaseWriter, let observation = model.topics(inChannel: channel.id) else {
            return
        }
        do {
            for try await rows in observation.removeDuplicates().values(in: writer) {
                topics = rows
            }
        } catch {
            // Observation ends when the view goes away; nothing to recover.
        }
    }
}
