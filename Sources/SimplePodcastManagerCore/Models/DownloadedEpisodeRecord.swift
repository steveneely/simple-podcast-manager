import Foundation

public struct DownloadedEpisodeRecord: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var subscriptionID: UUID
    public var episodeID: String
    public var episodeTitle: String
    // Optional so existing SQLite payloads and backups decode without a migration.
    public private(set) var titleAliases: [String]?

    public var preparationAction: PreparationAction
    public var downloadedAt: Date

    public init(
        subscriptionID: UUID,
        episodeID: String,
        episodeTitle: String,
        preparationAction: PreparationAction,
        downloadedAt: Date
    ) {
        self.id = "\(subscriptionID.uuidString.lowercased())::\(episodeID)"
        self.subscriptionID = subscriptionID
        self.episodeID = episodeID
        self.episodeTitle = episodeTitle
        self.preparationAction = preparationAction
        self.downloadedAt = downloadedAt
    }

    public var knownTitles: [String] { [episodeTitle] + (titleAliases ?? []) }

    public mutating func rememberTitle(_ title: String) {
        guard !episodeID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !knownTitles.contains(where: { $0.caseInsensitiveCompare(title) == .orderedSame }) else { return }
        titleAliases = (titleAliases ?? []) + [title]
    }
}
