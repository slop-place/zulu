import SwiftUI
import ZuluShare

/// Pick where it goes, add a word if you like, send.
struct ShareView: View {
    let model: ShareModel

    var body: some View {
        NavigationStack {
            Group {
                if let index = model.index {
                    ShareTargetList(index: index, model: model)
                        .navigationDestination(for: ShareDirectory.Channel.self) { channel in
                            ShareTopicList(channel: channel, index: index, model: model)
                        }
                } else {
                    ContentUnavailableView("Sign in to Zulu first", systemImage: "person.crop.circle")
                }
            }
            .navigationTitle("Share")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { model.cancel() }
                        .disabled(model.phase == .sent)
                }
            }
        }
    }
}

private extension View {
    func shareList(_ model: ShareModel) -> some View {
        listStyle(.plain)
            .scrollDismissesKeyboard(.interactively)
            .disabled(model.phase != .composing)
            .safeAreaInset(edge: .bottom, spacing: 0) { ShareComposer(model: model).background(.bar) }
    }
}

/// Recent conversations and channels; people too once something is typed.
private struct ShareTargetList: View {
    let index: ShareIndex
    let model: ShareModel
    @State private var query = ""

    var body: some View {
        let results = index.results(for: query)
        List {
            section(query.isEmpty ? "Recent" : "Conversations", results.conversations)
            if !results.channels.isEmpty {
                Section("Channels") {
                    ForEach(results.channels) { channel in channelRow(channel) }
                }
            }
            section("People", results.people)
        }
        .shareList(model)
        .overlay {
            if results.isEmpty { ContentUnavailableView.search(text: query) }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always))
    }

    @ViewBuilder
    private func section(_ title: String, _ targets: [ShareTarget]) -> some View {
        if !targets.isEmpty {
            Section(title) {
                ForEach(targets) { ShareTargetRow(target: $0, model: model) }
            }
        }
    }

    @ViewBuilder
    private func channelRow(_ channel: ShareDirectory.Channel) -> some View {
        if channel.isForum {
            NavigationLink(value: channel) {
                HStack(spacing: ShareTargetRow.spacing) {
                    ShareChannelIcon(isForum: true, isRestricted: channel.isRestricted)
                    Text("#\(channel.name)").lineLimit(1)
                }
            }
        } else if let target = index.target(for: channel.chatPlace) {
            ShareTargetRow(target: target, model: model)
        }
    }
}

/// A forum channel's topics, or a new one under whatever was typed.
private struct ShareTopicList: View {
    let channel: ShareDirectory.Channel
    let index: ShareIndex
    let model: ShareModel
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var newTopic: String? {
        let name = query.trimmingCharacters(in: .whitespaces)
        let exists = channel.topics.contains { $0.localizedCaseInsensitiveCompare(name) == .orderedSame }
        return name.isEmpty || exists ? nil : name
    }

    var body: some View {
        List {
            if let newTopic, let target = index.target(for: .topic(channelID: channel.id, name: newTopic)) {
                Button { choose(target) } label: {
                    Label("New topic “\(newTopic)”", systemImage: "plus.bubble")
                }
            }
            ForEach(index.topics(in: channel, matching: query)) { target in
                ShareTargetRow(target: target, model: model, showsChannel: false) { choose(target) }
            }
        }
        .shareList(model)
        .navigationTitle("#\(channel.name)")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Topic")
    }

    private func choose(_ target: ShareTarget) {
        model.toggle(target)
        if model.isSelected(target) { dismiss() }
    }
}

private struct ShareTargetRow: View {
    let target: ShareTarget
    let model: ShareModel
    var showsChannel = true
    var action: (() -> Void)?

    static let spacing: CGFloat = 12

    var body: some View {
        let selected = model.isSelected(target)
        Button {
            if let action { action() } else { model.toggle(target) }
        } label: {
            HStack(spacing: Self.spacing) {
                ShareTargetIcon(target: target, model: model)
                VStack(alignment: .leading, spacing: 1) {
                    Text(target.title).foregroundStyle(TextTone.body).lineLimit(1)
                    if showsChannel, let subtitle = target.subtitle {
                        Text(subtitle).font(.footnote).foregroundStyle(TextTone.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: Self.spacing)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(TextTone.tertiary))
                    .contentTransition(.symbolEffect(.replace))
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A person's picture, or the mark of the channel a topic is in.
struct ShareTargetIcon: View {
    let target: ShareTarget
    let model: ShareModel

    static let size: CGFloat = 36
    static let pictureSize = CGSize(width: 120, height: 120)

    var body: some View {
        switch target.place {
        case .topic:
            ShareChannelIcon(isForum: false, isRestricted: false, isTopic: target.subtitle != nil)
        case .direct:
            Group {
                if let picture = target.avatarURL.flatMap({ model.pictures[$0] }) {
                    Image(uiImage: picture).resizable().scaledToFill()
                        .frame(width: Self.size, height: Self.size)
                        .clipShape(.circle)
                } else {
                    Avatar(name: target.title, size: Self.size)
                }
            }
            .accessibilityHidden(true)
            .task(id: target.avatarURL) {
                if let path = target.avatarURL { await model.loadPicture(at: path) }
            }
        }
    }
}

private struct ShareChannelIcon: View {
    let isForum: Bool
    let isRestricted: Bool
    var isTopic = false

    var body: some View {
        ChannelIcon(isForum: isForum, restricted: isRestricted, isTopic: isTopic)
            .foregroundStyle(TextTone.secondary)
            .frame(width: ShareTargetIcon.size, height: ShareTargetIcon.size)
            .background(.quaternary.opacity(0.6), in: .circle)
            .accessibilityHidden(true)
    }
}
