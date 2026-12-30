import SwiftUI
import ZuluCompose
import ZuluMarkup

/// A picture as a thumbnail with its remove button on the corner; any other file, or a
/// failed upload, as a chip with its name and progress or failure.
struct UploadCard: View {
    let upload: PendingUpload
    let thumbnail: Image?
    /// False while the upload waits for Send.
    var showsProgress = true
    let retry: () -> Void
    let remove: () -> Void

    private static let width: CGFloat = 220
    private static let cornerRadius: CGFloat = 10
    private static let iconCornerRadius: CGFloat = 7
    private static let iconSize: CGFloat = 36
    private static let padding: CGFloat = 8
    private static let spacing: CGFloat = 8
    private static let borderWidth: CGFloat = 0.5
    private static let textSpacing: CGFloat = 4
    private static let iconTintOpacity = 0.15
    private static let fillOpacity = 0.5
    private static let removeSymbol = "xmark.circle.fill"
    private static let retrySymbol = "arrow.clockwise.circle.fill"
    private static let failedSymbol = "exclamationmark.triangle.fill"
    private static let tileSize: CGFloat = 64
    private static let badgeInset: CGFloat = 3
    private static let badgeBackdropOpacity = 0.6
    private static let uploadingDimOpacity = 0.35

    private var fileExtension: String {
        URL(filePath: upload.filename).pathExtension.lowercased()
    }

    var body: some View {
        Group {
            if upload.isImage, !isFailed {
                pictureTile
            } else {
                fileChip
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var pictureTile: some View {
        Group {
            if let thumbnail {
                thumbnail
                    .resizable()
                    .scaledToFill()
            } else {
                icon
            }
        }
        .frame(width: Self.tileSize, height: Self.tileSize)
        .overlay {
            if showsProgress, case .uploading(let fraction) = upload.state {
                Color.black.opacity(Self.uploadingDimOpacity)
                ProgressView(value: fraction)
                    .progressViewStyle(.circular)
                    .tint(.white)
                    .accessibilityLabel("Uploading")
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Self.cornerRadius))
        .overlay {
            RoundedRectangle(cornerRadius: Self.cornerRadius)
                .strokeBorder(.quaternary, lineWidth: Self.borderWidth)
        }
        .overlay(alignment: .topTrailing) {
            Button(action: remove) {
                Image(systemName: Self.removeSymbol)
                    .font(.title3)
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, .black.opacity(Self.badgeBackdropOpacity))
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .padding(Self.badgeInset)
            .accessibilityLabel("Remove \(upload.filename)")
        }
        .help(upload.filename)
    }

    private var fileChip: some View {
        HStack(spacing: Self.spacing) {
            icon
            VStack(alignment: .leading, spacing: Self.textSpacing) {
                Text(upload.filename)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                status
            }
            Spacer(minLength: 0)
            if isFailed {
                control(Self.retrySymbol, label: "Retry \(upload.filename)", action: retry)
            }
            control(Self.removeSymbol, label: "Remove \(upload.filename)", action: remove)
        }
        .padding(Self.padding)
        .frame(width: Self.width)
        .background(.quaternary.opacity(Self.fillOpacity), in: RoundedRectangle(cornerRadius: Self.cornerRadius))
        .overlay {
            RoundedRectangle(cornerRadius: Self.cornerRadius)
                .strokeBorder(.quaternary, lineWidth: Self.borderWidth)
        }
    }

    private func control(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.title3)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(TextTone.secondary)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    @ViewBuilder
    private var icon: some View {
        if !isFailed, let thumbnail {
            thumbnail
                .resizable()
                .scaledToFill()
                .frame(width: Self.iconSize, height: Self.iconSize)
                .clipShape(RoundedRectangle(cornerRadius: Self.iconCornerRadius))
        } else {
            Image(systemName: isFailed ? Self.failedSymbol : AttachmentKind(fileExtension: fileExtension).symbol)
                .font(.title3)
                .foregroundStyle(tint)
                .frame(width: Self.iconSize, height: Self.iconSize)
                .background(tint.opacity(Self.iconTintOpacity), in: RoundedRectangle(cornerRadius: Self.iconCornerRadius))
        }
    }

    private var tint: AnyShapeStyle {
        isFailed ? AnyShapeStyle(.red) : AnyShapeStyle(.tint)
    }

    @ViewBuilder
    private var status: some View {
        switch upload.state {
        case .uploading(let fraction) where showsProgress:
            ProgressView(value: fraction)
                .progressViewStyle(.linear)
                .accessibilityLabel("Uploading")
        case .uploading, .uploaded:
            Text(fileExtension.uppercased())
                .font(.caption)
                .foregroundStyle(TextTone.secondary)
        case .failed(let message):
            Text("Failed")
                .font(.caption)
                .foregroundStyle(.red)
                .help(message)
                .accessibilityHint(message)
        }
    }

    private var isFailed: Bool {
        if case .failed = upload.state { true } else { false }
    }
}

extension AttachmentKind {
    var symbol: String {
        switch self {
        case .image: "photo"
        case .video: "film"
        case .audio: "waveform"
        case .pdf: "doc.richtext"
        case .archive: "doc.zipper"
        case .spreadsheet: "tablecells"
        case .presentation: "rectangle.on.rectangle"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .text: "doc.text"
        case .other: "doc"
        }
    }
}
