import Foundation

public struct ManagedDeviceLibraryInventory: Equatable, Sendable {
    public let deviceID: String
    public let podcastDirectoryURL: URL
    public let subscriptionIDs: Set<UUID>
    private let managedDirectoryURLsBySubscriptionID: [UUID: URL]
    private let filesBySubscriptionID: [UUID: [URL]]

    private var matchesBySubscriptionID: [UUID: [String: URL]] = [:]

    // Resolve against the whole podcast once. A playlist or a subset of prepared
    // episodes alone cannot establish that an old title identifies just one episode.
    public mutating func indexEpisodes(
        _ episodes: [Episode],
        subscriptions: [PodcastSubscription],
        downloads: [DownloadedEpisodeRecord]
    ) {
        matchesBySubscriptionID = [:]
        let episodesByPodcast = Dictionary(grouping: episodes, by: \.subscriptionID)
        let downloadsByPodcast = Dictionary(grouping: downloads, by: \.subscriptionID)
        for subscription in subscriptions {
            let files = files(for: subscription)
            guard !files.isEmpty, let current = episodesByPodcast[subscription.id] else { continue }
            var history: [String: DownloadedEpisodeRecord] = [:]
            for record in downloadsByPodcast[subscription.id] ?? [] {
                history[record.episodeID] = record
            }
            matchesBySubscriptionID[subscription.id] = EpisodeFileName.uniqueConservativeMatches(
                in: files,
                to: current,
                subscription: subscription,
                downloadsByEpisodeID: history
            )
        }
    }

    public func conservativeMatch(for episode: Episode) -> URL? {
        guard let subscriptionID = episode.subscriptionID,
              let file = matchesBySubscriptionID[subscriptionID]?[episode.id],
              let date = episode.publicationDate,
              let fileDate = EpisodeFileName.publicationDate(from: file),
              EpisodeFileName.samePublicationDay(date, fileDate) else { return nil }
        return file
    }

    public init(
        device: DeviceInfo,
        subscriptions: [PodcastSubscription],
        managedDirectoryURLsBySubscriptionID: [UUID: URL],
        filesBySubscriptionID: [UUID: [URL]]
    ) {
        self.deviceID = device.id
        self.podcastDirectoryURL = device.podcastDirectoryURL.standardizedFileURL
        self.subscriptionIDs = Set(subscriptions.map(\.id))
        self.managedDirectoryURLsBySubscriptionID = managedDirectoryURLsBySubscriptionID
        self.filesBySubscriptionID = filesBySubscriptionID
    }

    public func canBeUsed(on device: DeviceInfo, subscriptions: [PodcastSubscription]) -> Bool {
        deviceID == device.id
            && podcastDirectoryURL == device.podcastDirectoryURL.standardizedFileURL
            && subscriptionIDs == Set(subscriptions.map(\.id))
    }

    /// Reuse a completed inventory only when removing subscriptions on the same device and folder.
    public func retaining(
        subscriptions: [PodcastSubscription],
        on device: DeviceInfo
    ) -> ManagedDeviceLibraryInventory? {
        let retainedIDs = Set(subscriptions.map(\.id))
        guard deviceID == device.id,
              podcastDirectoryURL == device.podcastDirectoryURL.standardizedFileURL,
              retainedIDs.isSubset(of: subscriptionIDs) else { return nil }
        return ManagedDeviceLibraryInventory(
            device: device,
            subscriptions: subscriptions,
            managedDirectoryURLsBySubscriptionID: managedDirectoryURLsBySubscriptionID.filter { retainedIDs.contains($0.key) },
            filesBySubscriptionID: filesBySubscriptionID.filter { retainedIDs.contains($0.key) }
        )
    }

    public func managedDirectoryURL(for subscription: PodcastSubscription, on device: DeviceInfo) -> URL {
        managedDirectoryURLsBySubscriptionID[subscription.id]
            ?? device.podcastDirectoryURL.appendingPathComponent(
                EpisodeFileName.directoryName(for: subscription),
                isDirectory: true
            )
    }

    public func files(for subscription: PodcastSubscription) -> [URL] {
        filesBySubscriptionID[subscription.id] ?? []
    }

    public var allManagedFileURLs: Set<URL> {
        Set(filesBySubscriptionID.values.joined().map(\.standardizedFileURL))
    }
}

public struct ManagedDeviceLibraryInventoryBuilder: Sendable {
    private let deviceLibrary: any DeviceLibraryInspecting
    private let managedDirectoryResolver: ManagedDirectoryResolver

    public init(
        deviceLibrary: any DeviceLibraryInspecting = FileSystemDeviceLibrary(),
        managedDirectoryResolver: ManagedDirectoryResolver = ManagedDirectoryResolver()
    ) {
        self.deviceLibrary = deviceLibrary
        self.managedDirectoryResolver = managedDirectoryResolver
    }

    public func makeInventory(
        device: DeviceInfo,
        subscriptions: [PodcastSubscription]
    ) throws -> ManagedDeviceLibraryInventory {
        try Task.checkCancellation()
        let candidateDirectories = try deviceLibrary.directories(in: device.podcastDirectoryURL)
        var managedDirectoryURLsBySubscriptionID: [UUID: URL] = [:]
        var filesBySubscriptionID: [UUID: [URL]] = [:]

        for subscription in subscriptions {
            try Task.checkCancellation()
            let managedDirectoryURL = managedDirectoryResolver.managedDirectoryURL(
                for: subscription,
                on: device,
                candidateDirectories: candidateDirectories
            )
            let files = try deviceLibrary.files(in: managedDirectoryURL)
                .filter { EpisodeFileName.isManagedEpisodeFile($0, for: subscription) }
            managedDirectoryURLsBySubscriptionID[subscription.id] = managedDirectoryURL
            filesBySubscriptionID[subscription.id] = Self.sortFiles(files)
        }

        return ManagedDeviceLibraryInventory(
            device: device,
            subscriptions: subscriptions,
            managedDirectoryURLsBySubscriptionID: managedDirectoryURLsBySubscriptionID,
            filesBySubscriptionID: filesBySubscriptionID
        )
    }

    private static func sortFiles(_ files: [URL]) -> [URL] {
        files.sorted { lhs, rhs in
            switch (EpisodeFileName.publicationDate(from: lhs), EpisodeFileName.publicationDate(from: rhs)) {
            case let (lhsDate?, rhsDate?):
                if lhsDate != rhsDate {
                    return lhsDate > rhsDate
                }
            case (.some, .none):
                return true
            case (.none, .some):
                return false
            case (.none, .none):
                break
            }

            return lhs.lastPathComponent.localizedCaseInsensitiveCompare(rhs.lastPathComponent) == .orderedAscending
        }
    }
}
