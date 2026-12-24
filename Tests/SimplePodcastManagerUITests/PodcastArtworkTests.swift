import AppKit
import Testing
@testable import SimplePodcastManagerCore
@testable import SimplePodcastManagerUI

@MainActor
struct PodcastArtworkTests {
    @Test
    func preservesCoverAcrossFailedReplacementAndRestartWithoutLeakingToAnotherPodcast() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let podcast = PodcastSubscription(title: "Example", rssURL: URL(string: "https://example.com/rss")!)
        let good = ArtworkLoadRequest(podcast: podcast, url: ArtworkStub.validURL, allowsInsecureHTTP: false)
        let invalid = ArtworkLoadRequest(
            podcast: podcast, url: URL(string: "https://example.com/invalid"), allowsInsecureHTTP: false
        )
        func makeLoader() -> ArtworkLoader {
            ArtworkLoader(cache: PodcastArtworkCache(directoryURL: directory, dataLoader: ArtworkStub()))
        }
        let loader = makeLoader()
        await loader.load(good)
        let original = try #require(loader.image(for: good))
        await loader.load(invalid)
        #expect(loader.image(for: invalid) === original)

        let restarted = makeLoader()
        let offline = ArtworkLoadRequest(
            podcast: podcast, url: URL(string: "https://example.com/offline"), allowsInsecureHTTP: false
        )
        await restarted.load(offline)
        #expect(restarted.image(for: offline) != nil)
        var changed = podcast
        changed.rssURL = URL(string: "https://example.com/different")!
        let other = ArtworkLoadRequest(podcast: changed, url: offline.url, allowsInsecureHTTP: false)
        #expect(restarted.image(for: other) == nil)
        await restarted.load(other)
        #expect(restarted.image(for: other) == nil)

        try JSONFeedCacheStore(directoryURL: directory).deleteCachedFeed(for: podcast.id)
        let removed = makeLoader()
        await removed.load(offline)
        #expect(removed.image(for: offline) == nil)
    }
}

private struct ArtworkStub: HTTPDataResourceLoading {
    static let validURL = URL(string: "https://example.com/cover.png")!

    func data(from sourceURL: URL, allowsInsecureHTTP: Bool) async throws -> Data {
        if sourceURL == Self.validURL {
            // One-pixel PNG.
            return Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
        }
        if sourceURL.lastPathComponent == "invalid" { return Data("Not an image".utf8) }
        throw URLError(.notConnectedToInternet)
    }
}
