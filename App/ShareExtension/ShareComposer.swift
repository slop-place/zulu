import SwiftUI
import ZuluShare

/// Who it goes to, what goes, and Send: the app's own compose bar, cut down to a share.
struct ShareComposer: View {
    @Bindable var model: ShareModel

    private static let controlSize: CGFloat = 26
    private static let fieldCornerRadius: CGFloat = 20
    private static let fieldMinHeight: CGFloat = 40
    private static let inset: CGFloat = 7
    private static let spacing: CGFloat = 8
    private static let lines = 1...5

    var body: some View {
        VStack(alignment: .leading, spacing: Self.spacing) {
            if let error = model.error {
                Text(error).font(.caption).foregroundStyle(.red)
            }
            if !model.selection.isEmpty { recipients }
            HStack(alignment: .bottom, spacing: Self.spacing) {
                VStack(alignment: .leading, spacing: 0) {
                    if !model.uploads.isEmpty { files }
                    TextField("Message", text: $model.text, axis: .vertical)
                        .lineLimit(Self.lines)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .frame(minHeight: Self.fieldMinHeight)
                }
                .glassEffect(.regular, in: .rect(cornerRadius: Self.fieldCornerRadius))
                .disabled(model.phase != .composing)
                sendButton
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, Self.spacing)
        .animation(.snappy(duration: 0.2), value: model.selection)
        .animation(.snappy(duration: 0.2), value: model.phase)
    }

    private var recipients: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(model.selection) { target in
                    Button { model.toggle(target) } label: {
                        HStack(spacing: 4) {
                            Text(target.title).font(.callout).lineLimit(1)
                            if let subtitle = target.subtitle {
                                Text(subtitle).font(.footnote).foregroundStyle(TextTone.secondary).lineLimit(1)
                            }
                            Image(systemName: "xmark").font(.caption2.weight(.bold)).foregroundStyle(TextTone.secondary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .glassEffect(.regular.interactive(), in: .capsule)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove \([target.title, target.subtitle].compactMap(\.self).joined(separator: ", "))")
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .disabled(model.phase != .composing)
    }

    private var files: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Self.spacing) {
                ForEach(model.uploads.items) { upload in
                    UploadCard(
                        upload: upload,
                        thumbnail: model.thumbnails[upload.id].map(Image.init(uiImage:)),
                        showsProgress: model.phase != .composing,
                        retry: { model.retryFile(upload.id) },
                        remove: { model.removeFile(upload.id) }
                    )
                }
            }
        }
        .scrollIndicators(.hidden)
        .contentMargins(.horizontal, Self.inset, for: .scrollContent)
        .padding(.top, Self.inset)
        .clipShape(.rect(topLeadingRadius: Self.fieldCornerRadius, topTrailingRadius: Self.fieldCornerRadius))
    }

    private var sendButton: some View {
        Button(action: model.send) {
            Group {
                switch model.phase {
                case .composing: Image(systemName: "arrow.up")
                case .sending: ProgressView().tint(.white)
                case .sent: Image(systemName: "checkmark")
                }
            }
            .font(.body.weight(.semibold))
            .frame(width: Self.controlSize, height: Self.controlSize)
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.circle)
        .disabled(model.phase == .composing && !model.canSend)
        .accessibilityLabel("Send")
    }
}
