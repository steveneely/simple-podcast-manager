import AppKit
import SimplePodcastManagerCore
import SwiftUI

struct PodcastArtworkView: View {
    let podcast: PodcastSubscription?
    let artworkURL: URL?
    let allowsInsecureHTTP: Bool
    let size: CGFloat
    let cornerRadius: CGFloat
    @StateObject private var loader = ArtworkLoader()

    init(
        podcast: PodcastSubscription? = nil,
        artworkURL: URL?,
        allowsInsecureHTTP: Bool,
        size: CGFloat,
        cornerRadius: CGFloat = 10
    ) {
        self.podcast = podcast
        self.artworkURL = artworkURL
        self.allowsInsecureHTTP = allowsInsecureHTTP
        self.size = size
        self.cornerRadius = cornerRadius
    }

    var body: some View {
        let request = ArtworkLoadRequest(podcast: podcast, url: artworkURL, allowsInsecureHTTP: allowsInsecureHTTP)
        Group {
            if let image = loader.image(for: request) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius)
                .stroke(Color(NSColor.separatorColor), lineWidth: 1)
        )
        .task(id: request) {
            await loader.load(request)
        }
    }

    private var placeholder: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color.accentColor.opacity(0.35),
                    Color.accentColor.opacity(0.15),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: "dot.radiowaves.left.and.right")
                .font(.system(size: size * 0.34, weight: .semibold))
                .foregroundStyle(.white.opacity(0.92))
        }
    }
}

struct ArtworkLoadRequest: Equatable {
    let podcast: PodcastSubscription?
    let url: URL?
    let allowsInsecureHTTP: Bool

    func sharesCover(with other: Self) -> Bool {
        guard let podcast else { return self == other }
        return podcast.id == other.podcast?.id && podcast.rssURL == other.podcast?.rssURL
    }
}

@MainActor
final class ArtworkLoader: ObservableObject {
    @Published private var cover: (request: ArtworkLoadRequest, image: NSImage)?
    private let cache: PodcastArtworkCache

    init(cache: PodcastArtworkCache = .shared) {
        self.cache = cache
    }

    func image(for request: ArtworkLoadRequest) -> NSImage? {
        guard let cover, request.sharesCover(with: cover.request) else { return nil }
        return cover.image
    }

    func load(_ request: ArtworkLoadRequest) async {
        let podcast = request.podcast
        if image(for: request) == nil {
            cover = nil
            if let podcast, let saved = await cache.savedThumbnail(for: podcast),
               !Task.isCancelled, let image = NSImage(data: saved) {
                cover = (request, image)
            }
        }
        guard !Task.isCancelled, let url = request.url,
              let data = try? await cache.thumbnail(
                from: url, for: podcast, allowsInsecureHTTP: request.allowsInsecureHTTP
              ), !Task.isCancelled, let image = NSImage(data: data) else { return }
        cover = (request, image)
    }
}
