import SwiftUI

/// Zulip's uploads need the account's credentials, and they must only ever be sent to
/// the realm itself — never to Gravatar, a preview host, or anything off-origin.
/// `AsyncImage` cannot do that, so images load through the signed-in client instead.
struct RemoteImage: View {
    let path: String
    var fullSize: String?
    var alt: String?
    /// Width over height, when Zulip told us. Reserving the right height before the
    /// bytes arrive is what stops the list reflowing under a scroll.
    var aspectRatio: Double?

    @Environment(AppModel.self) private var model
    @Environment(AttachmentPreviewer.self) private var previewer
    @State private var loaded: (path: String, image: Image)?
    /// Set once a picture turns out to have more than one frame.
    @State private var playing: (path: String, animation: FrameAnimation)?
    @State private var failedPath: String?

    init(path: String, fullSize: String? = nil, alt: String? = nil, aspectRatio: Double? = nil) {
        self.path = path
        self.fullSize = fullSize
        self.alt = alt
        self.aspectRatio = aspectRatio
    }

    /// A reused row keeps its state, so a picture only counts if it was loaded for this path.
    private var image: Image? {
        if let loaded, loaded.path == path { return loaded.image }
        return DecodedImages.image(at: path) ?? fullSize.flatMap(DecodedImages.image(at:))
    }

    private var animation: FrameAnimation? {
        if let playing, playing.path == path { return playing.animation }
        return DecodedImages.animation(at: path)
    }

    private var failed: Bool { failedPath == path }

    private static let cornerRadius: CGFloat = 10

    var body: some View {
        Group {
            if let image {
                MovingPicture(animation: animation, cornerRadius: Self.cornerRadius) {
                    image.resizable().scaledToFit()
                }
                .clipShape(RoundedRectangle(cornerRadius: Self.cornerRadius))
                .frame(maxWidth: .infinity, alignment: .leading)
            } else if failed {
                Label(alt ?? "Image", systemImage: "photo")
                    .font(.footnote)
                    .foregroundStyle(TextTone.secondary)
                    .padding(8)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
            } else {
                RoundedRectangle(cornerRadius: 10)
                    .fill(.quaternary)
                    .aspectRatio(aspectRatio ?? 4.0 / 3.0, contentMode: .fit)
                    .overlay { ProgressView() }
            }
        }
        .frame(maxWidth: Self.maxSide, maxHeight: Self.maxSide, alignment: .leading)
        #if os(iOS)
        .keepsReaderInPlace()
        #endif
        .linkPointer(image != nil)
        .onTapGesture {
            guard image != nil else { return }
            previewer.preview(previewPaths, imagesOnly: true, model: model)
        }
        .task(id: path) {
            let path = path
            if image == nil {
                guard let data = await data(for: path),
                      let decoded = await Platform.decodedImage(from: data, maxPixelSize: Self.maxPixels)
                else {
                    // Scrolled away mid-fetch is not a failure; the next appearance fetches again.
                    if !Task.isCancelled { failedPath = path }
                    return
                }
                DecodedImages.store(decoded, at: path)
                loaded = (path, decoded.swiftUIImage)
            }
            await prepareAnimation(path)
        }
    }

    /// Caps height as well as width, so a tall photo cannot fill the conversation.
    private static let maxSide: CGFloat = 320
    /// The picture is shown at most `maxSide` points on a side, so it need not be decoded
    /// larger than that on a 3x screen.
    private static let maxPixels = 960
    /// Every frame of a moving picture is held at once, so they are kept smaller.
    private static let maxFramePixels = 640

    private func prepareAnimation(_ path: String) async {
        guard animation == nil, !DecodedImages.isStill(path),
              let data = await data(for: path)
        else { return }
        guard let decoded = await FrameAnimation.decode(data, maxPixelSize: Self.maxFramePixels) else {
            DecodedImages.markStill(path)
            return
        }
        DecodedImages.store(decoded, at: path)
        playing = (path, decoded)
    }

    /// The original stands in for the thumbnail when this device already has it, as it
    /// does for a picture it just sent, so the server's copy does not fetch it again.
    private func data(for path: String) async -> Data? {
        // A link around a picture can lead to a web page, whose HTML may be cached here too.
        if let fullSize, let original = AppModel.cachedImageData(at: fullSize), AnimatedPicture.isImage(original) {
            return original
        }
        return await model.imageData(at: path)
    }
}

extension RemoteImage {
    /// The original where the message linked to one, then the preview already on screen.
    private var previewPaths: [String] {
        [fullSize, path].compactMap { $0 }.filter { !$0.isEmpty }
    }

    /// The full-size upload, resolved against the realm since the server hands out a
    /// realm-relative path. `nil` when the message carried no link, in which case there is
    /// nothing bigger to see.
    @MainActor
    var fullSizeURL: URL? {
        guard let fullSize, !fullSize.isEmpty else { return nil }
        return URL(string: fullSize, relativeTo: RealmContext.realmURL)?.absoluteURL
    }
}

/// Small in-memory cache so scrolling back does not refetch. Bounded by bytes, since one
/// photo can weigh as much as hundreds of avatars.
final class ImageCache: Sendable {
    private static let totalBytesLimit = 64 * 1024 * 1024
    /// A file bigger than this is fetched again rather than pushing most of the cache out.
    private static let entryBytesLimit = 16 * 1024 * 1024

    // NSCache is thread-safe but not marked Sendable.
    nonisolated(unsafe) private let entries: NSCache<NSString, NSData> = {
        let cache = NSCache<NSString, NSData>()
        cache.totalCostLimit = totalBytesLimit
        return cache
    }()

    func value(for key: String) -> Data? {
        entries.object(forKey: key as NSString) as Data?
    }

    func insert(_ data: Data, for key: String) {
        guard data.count <= Self.entryBytesLimit else { return }
        entries.setObject(data as NSData, forKey: key as NSString, cost: data.count)
    }

    func remove(for key: String) {
        entries.removeObject(forKey: key as NSString)
    }
}

/// Decoded pictures, held so a row scrolled back into view draws at its final size in
/// its first frame, instead of starting as a placeholder and growing under the reader.
@MainActor
enum DecodedImages {
    private final class Box<Value> {
        let value: Value
        init(_ value: Value) { self.value = value }
    }

    private static let images: NSCache<NSString, Box<Image>> = {
        let cache = NSCache<NSString, Box<Image>>()
        cache.countLimit = 300
        cache.totalCostLimit = imageBytesLimit
        return cache
    }()

    private static let animations: NSCache<NSString, Box<FrameAnimation>> = {
        let cache = NSCache<NSString, Box<FrameAnimation>>()
        cache.totalCostLimit = animationBytesLimit
        return cache
    }()

    /// Pictures already known to have one frame, so showing one again does not fetch
    /// and inspect it again.
    private static var stills: Set<String> = []

    private static let imageBytesLimit = 128 * 1024 * 1024
    private static let animationBytesLimit = 96 * 1024 * 1024

    private static let emoji: NSCache<NSString, Box<EmojiFrames>> = {
        let cache = NSCache<NSString, Box<EmojiFrames>>()
        cache.countLimit = 300
        return cache
    }()

    static func image(at path: String) -> Image? {
        images.object(forKey: path as NSString)?.value
    }

    static func store(_ frame: DecodedFrame, at path: String) {
        images.setObject(Box(frame.swiftUIImage), forKey: path as NSString, cost: frame.cost)
    }

    static func animation(at path: String) -> FrameAnimation? {
        animations.object(forKey: path as NSString)?.value
    }

    static func store(_ animation: FrameAnimation, at path: String) {
        animations.setObject(Box(animation), forKey: path as NSString, cost: animation.cost)
    }

    static func isStill(_ path: String) -> Bool { stills.contains(path) }

    static func markStill(_ path: String) { stills.insert(path) }

    /// Keyed by height as well, since a text size change needs the emoji redrawn.
    static func emoji(at url: String, height: CGFloat) -> EmojiFrames? {
        emoji.object(forKey: "\(height)|\(url)" as NSString)?.value
    }

    static func store(_ frames: EmojiFrames, at url: String, height: CGFloat) {
        emoji.setObject(Box(frames), forKey: "\(height)|\(url)" as NSString)
    }
}
