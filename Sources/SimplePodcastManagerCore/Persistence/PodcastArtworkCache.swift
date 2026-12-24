import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Only subscribed podcasts retain a last good thumbnail across launches.
public actor PodcastArtworkCache {
    public static let shared = PodcastArtworkCache()

    private struct SavedCover: Codable {
        let rssURL: URL
        let thumbnail: Data
    }

    private let directoryURL: URL
    private let dataLoader: any HTTPDataResourceLoading
    private let thumbnails = NSCache<NSURL, NSData>()

    public init(
        directoryURL: URL = JSONFeedCacheStore.defaultDirectoryURL(),
        dataLoader: any HTTPDataResourceLoading = HTTPSFirstDataLoader(session: CachedHTTPSession.shared)
    ) {
        self.directoryURL = directoryURL
        self.dataLoader = dataLoader
        thumbnails.countLimit = 256
    }

    static func fileURL(in directory: URL, for id: UUID) -> URL {
        directory.appendingPathComponent("\(id.uuidString).cover")
    }

    public func savedThumbnail(for podcast: PodcastSubscription) -> Data? {
        let file = Self.fileURL(in: directoryURL, for: podcast.id)
        guard let data = try? Data(contentsOf: file),
              let saved = try? PropertyListDecoder().decode(SavedCover.self, from: data),
              saved.rssURL == podcast.rssURL else { return nil }
        return saved.thumbnail
    }

    public func thumbnail(from url: URL, for podcast: PodcastSubscription?, allowsInsecureHTTP: Bool) async throws -> Data? {
        let thumbnail: Data
        if let cached = thumbnails.object(forKey: url as NSURL) {
            thumbnail = cached as Data
        } else {
            let data = try await dataLoader.data(from: url, allowsInsecureHTTP: allowsInsecureHTTP)
            try Task.checkCancellation()
            guard let decoded = Self.makeThumbnail(data) else { return nil }
            thumbnail = decoded
            thumbnails.setObject(decoded as NSData, forKey: url as NSURL)
        }

        try Task.checkCancellation()
        if let podcast, savedThumbnail(for: podcast) != thumbnail {
            let file = Self.fileURL(in: directoryURL, for: podcast.id)
            let cover = SavedCover(rssURL: podcast.rssURL, thumbnail: thumbnail)
            // A cache write failure must not hide a valid image.
            try? FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
            try? PropertyListEncoder().encode(cover).write(to: file, options: .atomic)
        }
        return thumbnail
    }

    private static func makeThumbnail(_ data: Data) -> Data? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 256
        ]
        let result = NSMutableData()
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let destination = CGImageDestinationCreateWithData(result, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return result as Data
    }
}
