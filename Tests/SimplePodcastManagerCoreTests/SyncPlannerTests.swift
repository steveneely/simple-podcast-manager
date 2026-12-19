import Foundation
import Testing
@testable import SimplePodcastManagerCore

struct SyncPlannerTests {
    @Test
    func renamedEpisodeReusesOriginalFileForSyncPlaylistAndSelectedRemoval() throws {
        let device = makeDevice()
        let podcast = makeSubscription()
        var prepared = makePreparedEpisode(
            id: "guid", title: "Story Part 1: Guns",
            preparedFileName: "2026.08.29-Story Part 1-Guns-(Example Podcast).mp3"
        )
        prepared.episode.publicationDate = Date(timeIntervalSince1970: 1_788_000_000)
        let history = DownloadedEpisodeRecord(
            subscriptionID: podcast.id, episodeID: "guid", episodeTitle: "Story",
            preparationAction: .passthroughMP3, downloadedAt: Date(timeIntervalSince1970: 0)
        )
        let directory = device.podcastDirectoryURL.appendingPathComponent(podcast.title, isDirectory: true)
        let file = directory.appendingPathComponent("2026.08.29-Story-(Example Podcast).mp3")
        let earlier = directory.appendingPathComponent("2026.08.28-Earlier-(Example Podcast).mp3")
        let earliest = directory.appendingPathComponent("2026.08.27-Earliest-(Example Podcast).mp3")
        var inventory = ManagedDeviceLibraryInventory(
            device: device, subscriptions: [podcast],
            managedDirectoryURLsBySubscriptionID: [podcast.id: directory],
            filesBySubscriptionID: [podcast.id: [file, earlier, earliest]]
        )
        inventory.indexEpisodes([prepared.episode], subscriptions: [podcast], downloads: [history])
        let planner = makeTestPlanner(deviceLibrary: StubDeviceLibrary(filesByDirectory: [:]))
        let retention = try planner.makePlan(
            device: device, preparedEpisodes: [prepared], subscriptions: [podcast],
            cleanupPolicy: DeviceCleanupPolicy(maximumEpisodesPerPodcast: 3),
            managedInventory: inventory, ejectAfterSync: false
        )
        #expect(retention.cleanupCandidates.isEmpty)
        let entry = try #require(PodcastPlaylistEntry(episode: prepared.episode))
        let playlist = try PodcastPlaylist(name: "Commute", entries: [entry])
        let plan = try planner.makePlan(
            device: device, preparedEpisodes: [prepared], subscriptions: [podcast],
            managedInventory: inventory, podcastPlaylistLibrary: PodcastPlaylistLibrary(playlists: [playlist]),
            ejectAfterSync: false
        )
        #expect(plan.actions.count == 2)
        #expect(plan.actions.contains(.skip(reason: "Already on device: Story Part 1: Guns")))
        guard case .writePodcastPlaylist(_, let contents, 1) = plan.actions.last else {
            Issue.record("Expected a playlist containing the original file")
            return
        }
        #expect(String(decoding: contents, as: UTF8.self).contains(file.lastPathComponent))

        let removal = try planner.makePlan(
            device: device, preparedEpisodes: [prepared], subscriptions: [podcast],
            manualDeleteTargets: [file], managedInventory: inventory, ejectAfterSync: false
        )
        #expect(removal.actions.count == 2)
        #expect(removal.actions.contains(.deleteFromDevice(targetURL: file, fileSizeBytes: 1)))
        #expect(removal.actions.contains(.skip(reason: "Selected for removal from device: Story Part 1: Guns")))
    }

    @Test
    func plansCleanupForOwnedExistingEpisodesEvenWithoutPreparedDownloads() throws {
        let device = makeDevice()
        let directory = device.podcastDirectoryURL.appendingPathComponent("Example Podcast", isDirectory: true)
        let owned = directory.appendingPathComponent("2026.04.21-Episode 1-(Example Podcast).mp3")
        let unrelated = directory.appendingPathComponent("personal.mp3")
        let sidecar = directory.appendingPathComponent("._" + owned.lastPathComponent)
        let planner = makeTestPlanner(deviceLibrary: StubDeviceLibrary(filesByDirectory: [directory.path: [owned, unrelated, sidecar]]))
        let plan = try planner.makePlan(device: device, preparedEpisodes: [], subscriptions: [makeSubscription()], ejectAfterSync: false)
        #expect(plan.actions.isEmpty)
        #expect(plan.existingManagedEpisodeURLs == [owned])
        #expect(plan.metadataCleanupTargets == [owned])
    }

    @Test
    func plansCopyForPreparedEpisodeMissingFromDevice() throws {
        let device = makeDevice()
        let preparedEpisode = makePreparedEpisode(
            id: "ep-1",
            title: "Episode 1",
            preparedFileName: "Episode_1.mp3"
        )
        let planner = makeTestPlanner(deviceLibrary: StubDeviceLibrary(filesByDirectory: [:]))

        let plan = try planner.makePlan(
            device: device,
            preparedEpisodes: [preparedEpisode],
            subscriptions: [makeSubscription()],
            ejectAfterSync: false
        )

        #expect(
            plan.actions.contains(.copyToDevice(
                sourceURL: preparedEpisode.preparedFileURL,
                destinationURL: device.podcastDirectoryURL
                    .appendingPathComponent("Example Podcast", isDirectory: true)
                    .appendingPathComponent("Episode_1.mp3", isDirectory: false),
                fileSizeBytes: 1
            ))
        )
    }

    @Test
    func skipsCopyWhenDestinationAlreadyExists() throws {
        let device = makeDevice()
        let preparedEpisode = makePreparedEpisode(
            id: "ep-1",
            title: "Episode 1",
            preparedFileName: "2026.04.21-Episode 1-(Example Podcast).mp3"
        )
        let destinationURL = device.podcastDirectoryURL
            .appendingPathComponent("Example Podcast", isDirectory: true)
            .appendingPathComponent("2026.04.21-Episode 1-(Example Podcast).mp3", isDirectory: false)
        let planner = makeTestPlanner(
            deviceLibrary: StubDeviceLibrary(
                filesByDirectory: [
                    device.podcastDirectoryURL.appendingPathComponent("Example Podcast", isDirectory: true).standardizedFileURL.path: [destinationURL]
                ]
            )
        )

        let plan = try planner.makePlan(
            device: device,
            preparedEpisodes: [preparedEpisode],
            subscriptions: [makeSubscription()],
            ejectAfterSync: false
        )

        #expect(plan.actions.contains(.skip(reason: "Already on device: Episode 1")))
        #expect(!plan.actions.contains(where: {
            if case .copyToDevice = $0 { return true }
            return false
        }))
    }

    @Test
    func skipsCopyWhenTransliteratedUnicodeFileAlreadyExists() throws {
        let device = makeDevice()
        let subscription = PodcastSubscription(
            id: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!,
            title: "Hörspiel für große Hörer",
            rssURL: URL(string: "https://example.com/feed.xml")!
        )
        let episode = Episode(
            id: "unicode-episode",
            subscriptionID: subscription.id,
            podcastTitle: subscription.title,
            title: "Die größte Folge",
            enclosureURL: URL(string: "https://example.com/unicode.mp3")!,
            sourceFeedURL: subscription.rssURL
        )
        let preparedFileURL = URL(
            fileURLWithPath: "/tmp/\(EpisodeFileName.fileName(for: episode, fileExtension: "mp3"))"
        )
        let preparedEpisode = PreparedEpisode(
            episode: episode,
            sourceFileURL: preparedFileURL,
            preparedFileURL: preparedFileURL,
            preparationAction: .passthroughMP3
        )
        let podcastDirectory = device.podcastDirectoryURL.appendingPathComponent(
            "Horspiel fur grosse Horer",
            isDirectory: true
        )
        let podcastFile = podcastDirectory.appendingPathComponent(preparedFileURL.lastPathComponent)
        let planner = makeTestPlanner(
            deviceLibrary: StubDeviceLibrary(filesByDirectory: [podcastDirectory.path: [podcastFile]])
        )

        let plan = try planner.makePlan(
            device: device,
            preparedEpisodes: [preparedEpisode],
            subscriptions: [subscription],
            ejectAfterSync: false
        )

        #expect(plan.actions == [.skip(reason: "Already on device: Die größte Folge")])
    }

    @Test
    func appleDoubleSidecarDoesNotCountAsExistingEpisodeOnDevice() throws {
        let device = makeDevice()
        let preparedEpisode = makePreparedEpisode(
            id: "ep-1",
            title: "Episode 1",
            preparedFileName: "2026.04.21-Episode 1-(Example Podcast).mp3"
        )
        let sidecarURL = device.podcastDirectoryURL
            .appendingPathComponent("Example Podcast", isDirectory: true)
            .appendingPathComponent("._2026.04.21-Episode 1-(Example Podcast).mp3", isDirectory: false)
        let planner = makeTestPlanner(
            deviceLibrary: StubDeviceLibrary(
                filesByDirectory: [
                    device.podcastDirectoryURL.appendingPathComponent("Example Podcast", isDirectory: true).standardizedFileURL.path: [sidecarURL]
                ]
            )
        )

        let plan = try planner.makePlan(
            device: device,
            preparedEpisodes: [preparedEpisode],
            subscriptions: [makeSubscription()],
            ejectAfterSync: false
        )

        #expect(plan.actions.contains(where: {
            guard case .copyToDevice(_, let destinationURL, _) = $0 else { return false }
            return destinationURL.lastPathComponent == preparedEpisode.preparedFileURL.lastPathComponent
        }))
    }

    @Test
    func doesNotAutoDeleteManagedEpisodesWithoutManualSelection() throws {
        let device = makeDevice()
        let subscription = makeSubscription()
        let preparedEpisodes = [
            makePreparedEpisode(id: "ep-3", title: "Episode 3", preparedFileName: "Episode_3.mp3"),
            makePreparedEpisode(id: "ep-2", title: "Episode 2", preparedFileName: "Episode_2.mp3"),
        ]
        let managedDirectory = device.podcastDirectoryURL.appendingPathComponent("Example Podcast", isDirectory: true)
        let olderEpisodeURL = managedDirectory.appendingPathComponent("Episode_1.mp3", isDirectory: false)
        let currentEpisodeURL = managedDirectory.appendingPathComponent("Episode_2.mp3", isDirectory: false)
        let planner = makeTestPlanner(
            deviceLibrary: StubDeviceLibrary(
                filesByDirectory: [
                    managedDirectory.standardizedFileURL.path: [
                        olderEpisodeURL,
                        currentEpisodeURL,
                    ]
                ]
            )
        )

        let plan = try planner.makePlan(
            device: device,
            preparedEpisodes: preparedEpisodes,
            subscriptions: [subscription],
            ejectAfterSync: false
        )

        #expect(!plan.actions.contains(.deleteFromDevice(targetURL: olderEpisodeURL, fileSizeBytes: 1)))
        #expect(!plan.actions.contains(.deleteFromDevice(targetURL: currentEpisodeURL, fileSizeBytes: 1)))
    }

    @Test
    func cleanupKeepsLatestEpisodesAcrossExistingAndIncomingFiles() throws {
        let device = makeDevice()
        let subscription = makeSubscription()
        let managedDirectory = device.podcastDirectoryURL.appendingPathComponent("Example Podcast", isDirectory: true)
        let firstEpisodeURL = managedDirectory.appendingPathComponent("2026.01.01-First Episode-(Example Podcast).mp3")
        let secondEpisodeURL = managedDirectory.appendingPathComponent("2026.01.02-Second Episode-(Example Podcast).mp3")
        let thirdEpisodeURL = managedDirectory.appendingPathComponent("2026.01.03-Third Episode-(Example Podcast).mp3")
        let fourthEpisodeURL = managedDirectory.appendingPathComponent("2026.01.04-Fourth Episode-(Example Podcast).mp3")
        let missingDateURL = managedDirectory.appendingPathComponent("Undated Episode-(Example Podcast).mp3")
        let unrelatedAudioURL = managedDirectory.appendingPathComponent("2026.01.01-Favorite Song.mp3")
        let preparedEpisodes = [
            makePreparedEpisode(
                id: "sixth",
                title: "Sixth Episode",
                preparedFileName: "2026.01.06-Sixth Episode-(Example Podcast).mp3"
            ),
            makePreparedEpisode(
                id: "fifth",
                title: "Fifth Episode",
                preparedFileName: "2026.01.05-Fifth Episode-(Example Podcast).mp3"
            ),
        ]
        let planner = makeTestPlanner(
            deviceLibrary: StubDeviceLibrary(
                filesByDirectory: [
                    managedDirectory.path: [
                        firstEpisodeURL,
                        secondEpisodeURL,
                        thirdEpisodeURL,
                        fourthEpisodeURL,
                        missingDateURL,
                        unrelatedAudioURL,
                    ]
                ]
            )
        )

        let plan = try planner.makePlan(
            device: device,
            preparedEpisodes: preparedEpisodes,
            subscriptions: [subscription],
            cleanupPolicy: DeviceCleanupPolicy(maximumEpisodesPerPodcast: 3),
            ejectAfterSync: false
        )

        #expect(plan.cleanupCandidates.map(\.targetURL) == [
            firstEpisodeURL,
            secondEpisodeURL,
            thirdEpisodeURL,
        ])
        #expect(plan.actions.filter { if case .deleteFromDevice = $0 { true } else { false } }.count == 3)
        #expect(!plan.cleanupCandidates.map(\.targetURL).contains(missingDateURL))
        #expect(!plan.cleanupCandidates.map(\.targetURL).contains(unrelatedAudioURL))
        #expect(plan.playlistProtectedCleanupCandidates.isEmpty)
    }

    @Test
    func disabledCleanupDoesNotSuggestEpisodesBeyondAProspectiveLimit() throws {
        let device = makeDevice()
        let managedDirectory = device.podcastDirectoryURL.appendingPathComponent("Example Podcast", isDirectory: true)
        let oldEpisodeURL = managedDirectory.appendingPathComponent("2020.01.01-Old Episode-(Example Podcast).mp3")
        let planner = makeTestPlanner(
            deviceLibrary: StubDeviceLibrary(filesByDirectory: [managedDirectory.path: [oldEpisodeURL]])
        )

        let plan = try planner.makePlan(
            device: device,
            preparedEpisodes: [],
            subscriptions: [makeSubscription()],
            cleanupPolicy: DeviceCleanupPolicy(),
            ejectAfterSync: false
        )

        #expect(plan.cleanupCandidates.isEmpty)
        #expect(plan.actions.isEmpty)
    }

    @Test
    func excludedCleanupCandidateRemainsVisibleButIsNotDeleted() throws {
        let device = makeDevice()
        let subscription = makeSubscription()
        let managedDirectory = device.podcastDirectoryURL.appendingPathComponent("Example Podcast", isDirectory: true)
        let oldEpisodeURL = managedDirectory.appendingPathComponent("2026.01.01-Old Episode-(Example Podcast).mp3")
        let newerEpisodeURLs = (2...4).map { day in
            managedDirectory.appendingPathComponent("2026.01.0\(day)-Episode \(day)-(Example Podcast).mp3")
        }
        let planner = makeTestPlanner(
            deviceLibrary: StubDeviceLibrary(
                filesByDirectory: [managedDirectory.path: [oldEpisodeURL] + newerEpisodeURLs]
            )
        )

        let plan = try planner.makePlan(
            device: device,
            preparedEpisodes: [],
            subscriptions: [subscription],
            cleanupPolicy: DeviceCleanupPolicy(maximumEpisodesPerPodcast: 3),
            excludedCleanupTargets: [oldEpisodeURL],
            ejectAfterSync: false
        )

        #expect(plan.cleanupCandidates.map(\.targetURL) == [oldEpisodeURL])
        #expect(plan.actions.isEmpty)
    }

    @Test
    func selectedCleanupWinsWhenTheSameEpisodeIsStillPreparedLocally() throws {
        let device = makeDevice()
        let subscription = makeSubscription()
        let fileName = "2026.01.01-Old Episode-(Example Podcast).mp3"
        let preparedEpisode = makePreparedEpisode(
            id: "old",
            title: "Old Episode",
            preparedFileName: fileName
        )
        let managedDirectory = device.podcastDirectoryURL.appendingPathComponent("Example Podcast", isDirectory: true)
        let oldEpisodeURL = managedDirectory.appendingPathComponent(fileName)
        let newerEpisodeURLs = (2...4).map { day in
            managedDirectory.appendingPathComponent("2026.01.0\(day)-Episode \(day)-(Example Podcast).mp3")
        }
        let planner = makeTestPlanner(
            deviceLibrary: StubDeviceLibrary(
                filesByDirectory: [managedDirectory.path: [oldEpisodeURL] + newerEpisodeURLs]
            )
        )

        let plan = try planner.makePlan(
            device: device,
            preparedEpisodes: [preparedEpisode],
            subscriptions: [subscription],
            cleanupPolicy: DeviceCleanupPolicy(maximumEpisodesPerPodcast: 3),
            ejectAfterSync: false
        )

        #expect(plan.actions.contains(.deleteFromDevice(targetURL: oldEpisodeURL, fileSizeBytes: 1)))
        #expect(plan.actions.contains(.skip(reason: "Selected for removal from device: Old Episode")))
        #expect(!plan.actions.contains(.skip(reason: "Already on device: Old Episode")))
    }

    @Test
    func invalidEnabledCleanupPolicyFailsClosed() throws {
        let planner = makeTestPlanner(deviceLibrary: StubDeviceLibrary(filesByDirectory: [:]))

        #expect(throws: DeviceCleanupPolicyError.invalidMaximumEpisodesPerPodcast(4)) {
            try planner.makePlan(
                device: makeDevice(),
                preparedEpisodes: [],
                subscriptions: [makeSubscription()],
                cleanupPolicy: DeviceCleanupPolicy(maximumEpisodesPerPodcast: 4),
                ejectAfterSync: false
            )
        }
    }

    @Test
    func manualDeletionFreesARetentionSlotWithoutSelectingAnotherEpisode() throws {
        let device = makeDevice()
        let managedDirectory = device.podcastDirectoryURL.appendingPathComponent("Example Podcast", isDirectory: true)
        let episodeURLs = (1...4).map { day in
            managedDirectory.appendingPathComponent("2026.01.0\(day)-Episode \(day)-(Example Podcast).mp3")
        }
        let manuallyDeletedURL = episodeURLs[3]
        let planner = makeTestPlanner(
            deviceLibrary: StubDeviceLibrary(filesByDirectory: [managedDirectory.path: episodeURLs])
        )

        let plan = try planner.makePlan(
            device: device,
            preparedEpisodes: [],
            subscriptions: [makeSubscription()],
            manualDeleteTargets: [manuallyDeletedURL],
            cleanupPolicy: DeviceCleanupPolicy(maximumEpisodesPerPodcast: 3),
            ejectAfterSync: false
        )

        #expect(plan.cleanupCandidates.isEmpty)
        #expect(plan.actions == [.deleteFromDevice(targetURL: manuallyDeletedURL, fileSizeBytes: 1)])
    }

    @Test
    func olderIncomingEpisodeIsCopiedWithoutDeletingARetainedDeviceEpisode() throws {
        let device = makeDevice()
        let managedDirectory = device.podcastDirectoryURL.appendingPathComponent("Example Podcast", isDirectory: true)
        let existingURLs = (2...4).map { day in
            managedDirectory.appendingPathComponent("2026.01.0\(day)-Episode \(day)-(Example Podcast).mp3")
        }
        let preparedEpisode = makePreparedEpisode(
            id: "older",
            title: "Older Episode",
            preparedFileName: "2026.01.01-Older Episode-(Example Podcast).mp3"
        )
        let planner = makeTestPlanner(
            deviceLibrary: StubDeviceLibrary(filesByDirectory: [managedDirectory.path: existingURLs])
        )

        let plan = try planner.makePlan(
            device: device,
            preparedEpisodes: [preparedEpisode],
            subscriptions: [makeSubscription()],
            cleanupPolicy: DeviceCleanupPolicy(maximumEpisodesPerPodcast: 3),
            ejectAfterSync: false
        )

        #expect(plan.cleanupCandidates.isEmpty)
        #expect(plan.actions.contains { if case .copyToDevice = $0 { true } else { false } })
    }

    @Test
    func cleanupKeepsEpisodesTiedOnTheRetentionBoundary() throws {
        let device = makeDevice()
        let managedDirectory = device.podcastDirectoryURL.appendingPathComponent("Example Podcast", isDirectory: true)
        let unambiguouslyOldURL = managedDirectory.appendingPathComponent(
            "2026.01.02-Old Episode-(Example Podcast).mp3"
        )
        let tiedURLs = ["Alpha", "Beta", "Gamma"].map { title in
            managedDirectory.appendingPathComponent(
                "2026.01.03-\(title)-(Example Podcast).mp3"
            )
        }
        let newestURL = managedDirectory.appendingPathComponent(
            "2026.01.04-New Episode-(Example Podcast).mp3"
        )
        let planner = makeTestPlanner(
            deviceLibrary: StubDeviceLibrary(
                filesByDirectory: [managedDirectory.path: [unambiguouslyOldURL] + tiedURLs + [newestURL]]
            )
        )

        let plan = try planner.makePlan(
            device: device,
            preparedEpisodes: [],
            subscriptions: [makeSubscription()],
            cleanupPolicy: DeviceCleanupPolicy(maximumEpisodesPerPodcast: 3),
            ejectAfterSync: false
        )

        #expect(plan.cleanupCandidates.map(\.targetURL) == [unambiguouslyOldURL])
        #expect(tiedURLs.allSatisfy { tiedURL in
            !plan.actions.contains(.deleteFromDevice(targetURL: tiedURL, fileSizeBytes: 1))
        })
    }

    @Test
    func doesNotDeleteFilesOutsideManagedPodcastFolders() throws {
        let device = makeDevice()
        let preparedEpisode = makePreparedEpisode(
            id: "ep-1",
            title: "Episode 1",
            preparedFileName: "Episode_1.mp3"
        )
        let unmanagedFileURL = device.podcastDirectoryURL.appendingPathComponent("random_track.mp3", isDirectory: false)
        let planner = makeTestPlanner(
            deviceLibrary: StubDeviceLibrary(
                filesByDirectory: [
                    device.podcastDirectoryURL.standardizedFileURL.path: [unmanagedFileURL]
                ]
            )
        )

        let plan = try planner.makePlan(
            device: device,
            preparedEpisodes: [preparedEpisode],
            subscriptions: [makeSubscription()],
            ejectAfterSync: false
        )

        #expect(!plan.actions.contains(.deleteFromDevice(targetURL: unmanagedFileURL, fileSizeBytes: 1)))
    }

    @Test
    func plansDirectDeleteAndOptionalEject() throws {
        let device = makeDevice()
        let subscription = makeSubscription()
        let managedDirectory = device.podcastDirectoryURL.appendingPathComponent("Example Podcast", isDirectory: true)
        let existingFileURL = managedDirectory.appendingPathComponent("2026.04.21-Episode 1-(Example Podcast).mp3", isDirectory: false)
        let planner = makeTestPlanner(
            deviceLibrary: StubDeviceLibrary(
                filesByDirectory: [
                    managedDirectory.standardizedFileURL.path: [existingFileURL]
                ]
            )
        )

        let plan = try planner.makePlan(
            device: device,
            preparedEpisodes: [],
            subscriptions: [subscription],
            manualDeleteTargets: [existingFileURL],
            ejectAfterSync: true
        )

        #expect(plan.actions.contains(.deleteFromDevice(targetURL: existingFileURL, fileSizeBytes: 1)))
        #expect(plan.actions.contains(.ejectDevice(deviceRootURL: device.rootURL)))
    }

    @Test
    func ignoresManuallySelectedFilesThatAreNotManagedEpisodes() throws {
        let device = makeDevice()
        let subscription = makeSubscription()
        let managedDirectory = device.podcastDirectoryURL.appendingPathComponent("Example Podcast", isDirectory: true)
        let unmanagedFileURL = managedDirectory.appendingPathComponent("notes.txt", isDirectory: false)
        let unrelatedAudioURL = managedDirectory.appendingPathComponent("Favorite Song.mp3", isDirectory: false)
        let planner = makeTestPlanner(
            deviceLibrary: StubDeviceLibrary(
                filesByDirectory: [
                    managedDirectory.standardizedFileURL.path: [
                        unmanagedFileURL,
                        unrelatedAudioURL,
                    ]
                ]
            )
        )

        let plan = try planner.makePlan(
            device: device,
            preparedEpisodes: [],
            subscriptions: [subscription],
            manualDeleteTargets: [unmanagedFileURL, unrelatedAudioURL],
            ejectAfterSync: false
        )

        #expect(!plan.actions.contains(.deleteFromDevice(targetURL: unmanagedFileURL, fileSizeBytes: 1)))
        #expect(!plan.actions.contains(.deleteFromDevice(targetURL: unrelatedAudioURL, fileSizeBytes: 1)))
    }

    @Test
    func doesNotPlanDeleteWithoutManualSelection() throws {
        let device = makeDevice()
        let preparedEpisode = makePreparedEpisode(
            id: "ep-1",
            title: "Episode 1",
            preparedFileName: "Episode_1.mp3"
        )
        let planner = makeTestPlanner(deviceLibrary: StubDeviceLibrary(filesByDirectory: [:]))

        let plan = try planner.makePlan(
            device: device,
            preparedEpisodes: [preparedEpisode],
            subscriptions: [makeSubscription()],
            ejectAfterSync: false
        )

        #expect(!plan.actions.contains(where: {
            if case .deleteFromDevice = $0 { return true }
            return false
        }))
    }

    @Test
    func includesManuallySelectedDeviceFilesInDeletionPlan() throws {
        let device = makeDevice()
        let subscription = makeSubscription()
        let managedDirectory = device.podcastDirectoryURL.appendingPathComponent("Example Podcast", isDirectory: true)
        let existingFileURL = managedDirectory.appendingPathComponent("2026.04.21-Episode 1-(Example Podcast).mp3", isDirectory: false)
        let planner = makeTestPlanner(
            deviceLibrary: StubDeviceLibrary(
                filesByDirectory: [
                    managedDirectory.standardizedFileURL.path: [existingFileURL]
                ]
            )
        )

        let plan = try planner.makePlan(
            device: device,
            preparedEpisodes: [],
            subscriptions: [subscription],
            manualDeleteTargets: [existingFileURL],
            ejectAfterSync: false
        )

        #expect(plan.actions.contains(.deleteFromDevice(targetURL: existingFileURL, fileSizeBytes: 1)))
    }

    @Test
    func reusesExistingManagedFolderWhenSubscriptionTitlePunctuationChanges() throws {
        let device = makeDevice()
        let subscription = PodcastSubscription(
            id: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!,
            title: "Sean Carroll's Mindscape: Science, Society, Philosophy, Culture, Arts, and Ideas",
            rssURL: URL(string: "https://example.com/feed.xml")!
        )
        let preparedEpisode = makePreparedEpisode(
            id: "ep-1",
            title: "Episode 1",
            preparedFileName: "2026.04.21-Episode 1-(Sean Carroll).mp3"
        )
        let actualDirectory = device.podcastDirectoryURL.appendingPathComponent(
            "Sean Carroll's Mindscape, Science, Society, Philosophy, Culture, Arts, and Ideas",
            isDirectory: true
        )
        let planner = makeTestPlanner(
            deviceLibrary: StubDeviceLibrary(
                filesByDirectory: [
                    actualDirectory.standardizedFileURL.path: []
                ],
                directoriesByDirectory: [
                    device.podcastDirectoryURL.standardizedFileURL.path: [actualDirectory]
                ]
            )
        )

        let plan = try planner.makePlan(
            device: device,
            preparedEpisodes: [preparedEpisode],
            subscriptions: [subscription],
            ejectAfterSync: false
        )

        #expect(plan.actions.contains(where: {
            guard case .copyToDevice(_, let destinationURL, _) = $0 else { return false }
            return destinationURL.deletingLastPathComponent().standardizedFileURL == actualDirectory.standardizedFileURL
        }))
    }

    @Test
    func skipsDuplicateCopyWhenPodcastTitleChangedAfterExistingDeviceCopy() throws {
        let device = makeDevice()
        let subscription = PodcastSubscription(
            id: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!,
            title: "Entirely New Name",
            titleAliases: ["Original Podcast"],
            rssURL: URL(string: "https://example.com/feed.xml")!
        )
        let episode = Episode(
            id: "ep-1",
            subscriptionID: subscription.id,
            podcastTitle: subscription.title,
            title: "Episode Title",
            publicationDate: Date(timeIntervalSince1970: 1_788_000_000),
            enclosureURL: URL(string: "https://cdn.example.com/episode.mp3")!,
            sourceFeedURL: subscription.rssURL
        )
        let preparedEpisode = PreparedEpisode(
            episode: episode,
            sourceFileURL: URL(fileURLWithPath: "/tmp/current.mp3"),
            preparedFileURL: URL(fileURLWithPath: "/tmp/2026.08.29-Episode Title-(Entirely New Name).mp3"),
            preparationAction: .passthroughMP3
        )
        let existingDirectory = device.podcastDirectoryURL.appendingPathComponent("Original Podcast", isDirectory: true)
        let existingFile = existingDirectory.appendingPathComponent(
            "2026.08.29-Episode Title-(Original Podcast).mp3"
        )
        let planner = makeTestPlanner(
            deviceLibrary: StubDeviceLibrary(
                filesByDirectory: [existingDirectory.standardizedFileURL.path: [existingFile]],
                directoriesByDirectory: [device.podcastDirectoryURL.standardizedFileURL.path: [existingDirectory]]
            )
        )

        let plan = try planner.makePlan(
            device: device,
            preparedEpisodes: [preparedEpisode],
            subscriptions: [subscription],
            ejectAfterSync: false
        )

        #expect(plan.actions.contains(.skip(reason: "Already on device: Episode Title")))
        #expect(!plan.actions.contains { action in
            if case .copyToDevice = action { return true }
            return false
        })
    }

    @Test
    func enumeratesDeviceDirectoriesOnceWhenPlanningMultipleSubscriptions() throws {
        let device = makeDevice()
        let subscriptions = [
            PodcastSubscription(title: "First", rssURL: URL(string: "https://example.com/first.xml")!),
            PodcastSubscription(title: "Second", rssURL: URL(string: "https://example.com/second.xml")!),
        ]
        let deviceLibrary = CountingPlannerDeviceLibrary()
        let planner = makeTestPlanner(deviceLibrary: deviceLibrary)

        _ = try planner.makePlan(
            device: device,
            preparedEpisodes: [],
            subscriptions: subscriptions,
            ejectAfterSync: false
        )

        #expect(deviceLibrary.directoryRequestCount == 1)
        #expect(deviceLibrary.recursiveFileRequestCount == 0)
        #expect(deviceLibrary.directFileRequestCount == 2)
    }

    @Test
    func putsSelectedDeletionsBeforeCopiesWhenSpaceIsAlreadyAvailable() throws {
        let device = makeDevice()
        let preparedEpisode = makePreparedEpisode(
            id: "new",
            title: "New Episode",
            preparedFileName: "2026.07.18-New Episode-(Example Podcast).mp3"
        )
        let managedDirectory = device.podcastDirectoryURL
            .appendingPathComponent("Example Podcast", isDirectory: true)
        let deleteURL = managedDirectory
            .appendingPathComponent("2026.07.01-Old Episode-(Example Podcast).mp3")
        let planner = makeTestPlanner(
            deviceLibrary: StubDeviceLibrary(filesByDirectory: [managedDirectory.path: [deleteURL]]),
            storageInspector: TestSyncStorageInspector(
                availableBytes: 200,
                sizesByPath: [
                    preparedEpisode.preparedFileURL.path: 100,
                    deleteURL.path: 60,
                ]
            )
        )

        let plan = try planner.makePlan(
            device: device,
            preparedEpisodes: [preparedEpisode],
            subscriptions: [makeSubscription()],
            manualDeleteTargets: [deleteURL],
            ejectAfterSync: false
        )

        #expect(plan.actions.count == 2)
        #expect(plan.actions[0] == .deleteFromDevice(targetURL: deleteURL, fileSizeBytes: 60))
        #expect({ if case .copyToDevice = plan.actions[1] { true } else { false } }())
    }

    @Test
    func reportsTotalCopySizeWhenTheCompletePlanDoesNotFit() throws {
        let device = makeDevice()
        let firstEpisode = makePreparedEpisode(
            id: "first",
            title: "First Episode",
            preparedFileName: "First Episode.mp3"
        )
        let secondEpisode = makePreparedEpisode(
            id: "second",
            title: "Second Episode",
            preparedFileName: "Second Episode.mp3"
        )
        let planner = makeTestPlanner(
            deviceLibrary: StubDeviceLibrary(filesByDirectory: [:]),
            storageInspector: TestSyncStorageInspector(
                availableBytes: 100,
                sizesByPath: [
                    firstEpisode.preparedFileURL.path: 70,
                    secondEpisode.preparedFileURL.path: 80,
                ]
            )
        )

        #expect(throws: SyncCapacityError.insufficientCapacity(
            requiredBytes: 150,
            availableBytes: 100
        )) {
            try planner.makePlan(
                device: device,
                preparedEpisodes: [firstEpisode, secondEpisode],
                subscriptions: [makeSubscription()],
                ejectAfterSync: false
            )
        }
    }

    @Test
    func putsSelectedDeletionBeforeCopyWhenDeletionMakesTheSyncFit() throws {
        let device = makeDevice()
        let preparedEpisode = makePreparedEpisode(
            id: "new",
            title: "New Episode",
            preparedFileName: "2026.07.18-New Episode-(Example Podcast).mp3"
        )
        let managedDirectory = device.podcastDirectoryURL
            .appendingPathComponent("Example Podcast", isDirectory: true)
        let deleteURL = managedDirectory
            .appendingPathComponent("2026.07.01-Old Episode-(Example Podcast).mp3")
        let planner = makeTestPlanner(
            deviceLibrary: StubDeviceLibrary(filesByDirectory: [managedDirectory.path: [deleteURL]]),
            storageInspector: TestSyncStorageInspector(
                availableBytes: 50,
                sizesByPath: [
                    preparedEpisode.preparedFileURL.path: 100,
                    deleteURL.path: 60,
                ]
            )
        )

        let plan = try planner.makePlan(
            device: device,
            preparedEpisodes: [preparedEpisode],
            subscriptions: [makeSubscription()],
            manualDeleteTargets: [deleteURL],
            ejectAfterSync: false
        )

        #expect(plan.actions[0] == .deleteFromDevice(targetURL: deleteURL, fileSizeBytes: 60))
        #expect({ if case .copyToDevice = plan.actions[1] { true } else { false } }())
    }

    @Test
    func rejectsPlanWhenSelectedDeletionsStillDoNotMakeEnoughSpace() throws {
        let device = makeDevice()
        let preparedEpisode = makePreparedEpisode(
            id: "new",
            title: "New Episode",
            preparedFileName: "2026.07.18-New Episode-(Example Podcast).mp3"
        )
        let managedDirectory = device.podcastDirectoryURL
            .appendingPathComponent("Example Podcast", isDirectory: true)
        let deleteURL = managedDirectory
            .appendingPathComponent("2026.07.01-Old Episode-(Example Podcast).mp3")
        let planner = makeTestPlanner(
            deviceLibrary: StubDeviceLibrary(filesByDirectory: [managedDirectory.path: [deleteURL]]),
            storageInspector: TestSyncStorageInspector(
                availableBytes: 50,
                sizesByPath: [
                    preparedEpisode.preparedFileURL.path: 100,
                    deleteURL.path: 40,
                ]
            )
        )

        #expect(throws: SyncCapacityError.insufficientCapacity(
            requiredBytes: 100,
            availableBytes: 90
        )) {
            try planner.makePlan(
                device: device,
                preparedEpisodes: [preparedEpisode],
                subscriptions: [makeSubscription()],
                manualDeleteTargets: [deleteURL],
                ejectAfterSync: false
            )
        }
    }

    @Test
    func reportsExistingDestinationWithUnexpectedSizeAsIncomplete() throws {
        let device = makeDevice()
        let preparedEpisode = makePreparedEpisode(
            id: "new",
            title: "New Episode",
            preparedFileName: "2026.07.18-New Episode-(Example Podcast).mp3"
        )
        let managedDirectory = device.podcastDirectoryURL
            .appendingPathComponent("Example Podcast", isDirectory: true)
        let destinationURL = managedDirectory
            .appendingPathComponent(preparedEpisode.preparedFileURL.lastPathComponent)
        let planner = makeTestPlanner(
            deviceLibrary: StubDeviceLibrary(filesByDirectory: [managedDirectory.path: [destinationURL]]),
            storageInspector: TestSyncStorageInspector(
                sizesByPath: [
                    preparedEpisode.preparedFileURL.path: 100,
                    destinationURL.path: 25,
                ]
            )
        )

        #expect(throws: SyncCapacityError.incompleteExistingCopy(
            targetURL: destinationURL,
            expectedBytes: 100,
            actualBytes: 25
        )) {
            try planner.makePlan(
                device: device,
                preparedEpisodes: [preparedEpisode],
                subscriptions: [makeSubscription()],
                ejectAfterSync: false
            )
        }
    }

    @Test
    func plansDeleteThenCopyWhenReplacingAnIncompleteDeviceCopy() throws {
        let device = makeDevice()
        let preparedEpisode = makePreparedEpisode(
            id: "new",
            title: "New Episode",
            preparedFileName: "2026.07.18-New Episode-(Example Podcast).mp3"
        )
        let managedDirectory = device.podcastDirectoryURL
            .appendingPathComponent("Example Podcast", isDirectory: true)
        let destinationURL = managedDirectory
            .appendingPathComponent(preparedEpisode.preparedFileURL.lastPathComponent)
        let planner = makeTestPlanner(
            deviceLibrary: StubDeviceLibrary(filesByDirectory: [managedDirectory.path: [destinationURL]]),
            storageInspector: TestSyncStorageInspector(
                sizesByPath: [
                    preparedEpisode.preparedFileURL.path: 100,
                    destinationURL.path: 25,
                ]
            )
        )

        let plan = try planner.makePlan(
            device: device,
            preparedEpisodes: [preparedEpisode],
            subscriptions: [makeSubscription()],
            replacementTargets: [destinationURL],
            ejectAfterSync: false
        )

        #expect(plan.actions == [
            .deleteFromDevice(targetURL: destinationURL, fileSizeBytes: 25),
            .copyToDevice(
                sourceURL: preparedEpisode.preparedFileURL,
                destinationURL: destinationURL,
                fileSizeBytes: 100
            ),
        ])
    }

    @Test
    func writesPlaylistToConfiguredFolderUsingRelativeEpisodePath() throws {
        let baseDevice = makeDevice()
        let device = DeviceInfo(
            name: baseDevice.name,
            rootURL: baseDevice.rootURL,
            podcastDirectoryURL: baseDevice.podcastDirectoryURL,
            playlistDirectoryURL: baseDevice.rootURL.appendingPathComponent(
                "playlist_data",
                isDirectory: true
            )
        )
        let subscription = makeSubscription()
        let preparedEpisode = makePreparedEpisode(
            id: "playlist-episode",
            title: "Playlist Episode",
            preparedFileName: "2026.09.07-Playlist Episode-(Example Podcast).mp3"
        )
        let entry = try #require(PodcastPlaylistEntry(episode: preparedEpisode.episode))
        let playlist = try PodcastPlaylist(name: "Commute", entries: [entry])
        let planner = makeTestPlanner(deviceLibrary: StubDeviceLibrary(filesByDirectory: [:]))

        let plan = try planner.makePlan(
            device: device,
            preparedEpisodes: [preparedEpisode],
            subscriptions: [subscription],
            podcastPlaylistLibrary: PodcastPlaylistLibrary(playlists: [playlist]),
            ejectAfterSync: false
        )

        #expect(plan.actions.count == 2)
        #expect({ if case .copyToDevice = plan.actions[0] { true } else { false } }())
        guard case .writePodcastPlaylist(let destinationURL, let contents, let episodeCount) = plan.actions[1] else {
            Issue.record("Expected a playlist write after the episode copy")
            return
        }
        #expect(destinationURL == device.playlistDirectoryURL.appendingPathComponent("Commute.m3u"))
        #expect(episodeCount == 1)
        #expect(String(decoding: contents, as: UTF8.self) == "#EXTM3U\n..\\music\\Example Podcast\\2026.09.07-Playlist Episode-(Example Podcast).mp3\n")
    }

    @Test
    func removesOwnedDevicePlaylistWhenItHasNoDeviceEpisodes() throws {
        let device = makeDevice()
        let playlist = try PodcastPlaylist(name: "Commute")
        let playlistURL = device.podcastDirectoryURL.appendingPathComponent("Commute.m3u")
        let planner = makeTestPlanner(deviceLibrary: StubDeviceLibrary(filesByDirectory: [
            device.podcastDirectoryURL.path: [playlistURL],
        ]))

        let plan = try planner.makePlan(
            device: device,
            preparedEpisodes: [],
            subscriptions: [makeSubscription()],
            podcastPlaylistLibrary: PodcastPlaylistLibrary(
                playlists: [playlist],
                deviceStates: [
                    device.id: PodcastPlaylistDeviceState(ownedDeviceFileNames: ["Commute.m3u"]),
                ]
            ),
            ejectAfterSync: false
        )

        #expect(plan.actions == [.deleteEmptyPodcastPlaylist(targetURL: playlistURL)])
        #expect(plan.writtenPodcastPlaylistFileNames.isEmpty)
    }

    @Test
    func leavesUnownedDevicePlaylistUntouchedWhenSPMPlaylistIsEmpty() throws {
        let device = makeDevice()
        let playlist = try PodcastPlaylist(name: "Commute")
        let playlistURL = device.podcastDirectoryURL.appendingPathComponent("Commute.m3u")
        let planner = makeTestPlanner(deviceLibrary: StubDeviceLibrary(filesByDirectory: [
            device.podcastDirectoryURL.path: [playlistURL],
        ]))

        let plan = try planner.makePlan(
            device: device,
            preparedEpisodes: [],
            subscriptions: [makeSubscription()],
            podcastPlaylistLibrary: PodcastPlaylistLibrary(playlists: [playlist]),
            ejectAfterSync: false
        )

        #expect(plan.actions.isEmpty)
    }

    @Test
    func playlistCombinesExplicitAndAutomaticProjectedDeviceContents() throws {
        let device = makeDevice()
        let includedPodcast = makeSubscription()
        let excludedPodcast = PodcastSubscription(
            id: UUID(uuidString: "22222222-2222-2222-2222-222222222222")!,
            title: "Other Podcast",
            rssURL: URL(string: "https://example.com/other.xml")!
        )
        let includedDirectory = device.podcastDirectoryURL.appendingPathComponent(
            "Example Podcast",
            isDirectory: true
        )
        let excludedDirectory = device.podcastDirectoryURL.appendingPathComponent(
            "Other Podcast",
            isDirectory: true
        )
        let oldestURL = includedDirectory.appendingPathComponent(
            "2026.09.01-Oldest-(Example Podcast).mp3"
        )
        let deletedURL = includedDirectory.appendingPathComponent(
            "2026.09.03-Deleted-(Example Podcast).mp3"
        )
        let excludedURL = excludedDirectory.appendingPathComponent(
            "2026.09.06-Excluded-(Other Podcast).mp3"
        )
        var incoming = makePreparedEpisode(
            id: "incoming",
            title: "Incoming",
            preparedFileName: "2026.09.05-Incoming-(Example Podcast).mp3"
        )
        incoming.episode.publicationDate = ISO8601DateFormatter().date(
            from: "2026-09-05T00:00:00Z"
        )
        let explicitlyAddedEpisode = Episode(
            id: "explicit",
            subscriptionID: excludedPodcast.id,
            podcastTitle: excludedPodcast.title,
            title: "Excluded",
            publicationDate: ISO8601DateFormatter().date(from: "2026-09-06T00:00:00Z"),
            enclosureURL: URL(string: "https://example.com/explicit.mp3")!,
            sourceFeedURL: excludedPodcast.rssURL
        )
        let playlist = try PodcastPlaylist(
            name: "News",
            entries: [try #require(PodcastPlaylistEntry(episode: explicitlyAddedEpisode))],
            automaticRule: PodcastPlaylistAutomaticRule(
                source: .selectedPodcasts([includedPodcast.id]),
                maximumEpisodeCount: 2
            )
        )
        let planner = makeTestPlanner(deviceLibrary: StubDeviceLibrary(filesByDirectory: [
            includedDirectory.path: [oldestURL, deletedURL],
            excludedDirectory.path: [excludedURL],
        ]))

        let plan = try planner.makePlan(
            device: device,
            preparedEpisodes: [incoming],
            subscriptions: [includedPodcast, excludedPodcast],
            manualDeleteTargets: [deletedURL],
            podcastPlaylistLibrary: PodcastPlaylistLibrary(playlists: [playlist]),
            ejectAfterSync: false
        )

        guard let playlistAction = plan.actions.first(where: {
            if case .writePodcastPlaylist = $0 { return true }
            return false
        }), case .writePodcastPlaylist(_, let contents, let episodeCount) = playlistAction else {
            Issue.record("Expected a playlist write")
            return
        }
        #expect(episodeCount == 3)
        #expect(String(decoding: contents, as: UTF8.self) == """
        #EXTM3U
        Other Podcast\\2026.09.06-Excluded-(Other Podcast).mp3
        Example Podcast\\2026.09.05-Incoming-(Example Podcast).mp3
        Example Podcast\\2026.09.01-Oldest-(Example Podcast).mp3

        """)
    }

    @Test
    func recentlyDownloadedPlaylistContainsOnlyRecordedDownloads() throws {
        let device = makeDevice()
        let subscription = makeSubscription()
        let managedDirectory = device.podcastDirectoryURL.appendingPathComponent(
            "Example Podcast",
            isDirectory: true
        )
        let existingURL = managedDirectory.appendingPathComponent(
            "2026.09.01-Existing-(Example Podcast).mp3"
        )
        let incoming = makePreparedEpisode(
            id: "incoming",
            title: "Incoming",
            preparedFileName: "2026.09.07-Incoming-(Example Podcast).mp3"
        )
        let playlist = try PodcastPlaylist(
            name: "Fresh from Sync",
            automaticRule: PodcastPlaylistAutomaticRule(source: .recentlyDownloaded)
        )
        let planner = makeTestPlanner(deviceLibrary: StubDeviceLibrary(filesByDirectory: [
            managedDirectory.path: [existingURL]
        ]))

        let plan = try planner.makePlan(
            device: device,
            preparedEpisodes: [incoming],
            subscriptions: [subscription],
            podcastPlaylistLibrary: PodcastPlaylistLibrary(
                playlists: [playlist],
                recentlyDownloadedEntries: [
                    try #require(PodcastPlaylistEntry(episode: incoming.episode))
                ]
            ),
            ejectAfterSync: false
        )

        guard let playlistAction = plan.actions.first(where: {
            if case .writePodcastPlaylist = $0 { return true }
            return false
        }), case .writePodcastPlaylist(_, let contents, let episodeCount) = playlistAction else {
            Issue.record("Expected a playlist write")
            return
        }
        let playlistContents = String(decoding: contents, as: UTF8.self)
        #expect(episodeCount == 1)
        #expect(playlistContents.contains(incoming.preparedFileURL.lastPathComponent))
        #expect(!playlistContents.contains(existingURL.lastPathComponent))
    }

    @Test
    func automaticPlaylistExclusionsAndLimitApplyAfterExplicitEntries() throws {
        let device = makeDevice()
        let subscription = makeSubscription()
        let managedDirectory = device.podcastDirectoryURL.appendingPathComponent(
            "Example Podcast",
            isDirectory: true
        )
        let oldestURL = managedDirectory.appendingPathComponent(
            "2026.09.01-Oldest-(Example Podcast).mp3"
        )
        let excludedURL = managedDirectory.appendingPathComponent(
            "2026.09.02-Excluded-(Example Podcast).mp3"
        )
        let explicitURL = managedDirectory.appendingPathComponent(
            "2026.09.03-Explicit-(Example Podcast).mp3"
        )
        let explicitEpisode = Episode(
            id: "explicit",
            subscriptionID: subscription.id,
            podcastTitle: subscription.title,
            title: "Explicit",
            publicationDate: ISO8601DateFormatter().date(from: "2026-09-03T00:00:00Z"),
            enclosureURL: URL(string: "https://example.com/explicit.mp3")!,
            sourceFeedURL: subscription.rssURL
        )
        let excludedEpisode = Episode(
            id: "excluded",
            subscriptionID: subscription.id,
            podcastTitle: subscription.title,
            title: "Excluded",
            publicationDate: ISO8601DateFormatter().date(from: "2026-09-02T00:00:00Z"),
            enclosureURL: URL(string: "https://example.com/excluded.mp3")!,
            sourceFeedURL: subscription.rssURL
        )
        let playlist = try PodcastPlaylist(
            name: "Mixed",
            entries: [try #require(PodcastPlaylistEntry(episode: explicitEpisode))],
            automaticRule: PodcastPlaylistAutomaticRule(maximumEpisodeCount: 1),
            automaticExclusions: [try #require(
                PodcastPlaylistAutomaticExclusion(episode: excludedEpisode)
            )]
        )
        let planner = makeTestPlanner(deviceLibrary: StubDeviceLibrary(filesByDirectory: [
            managedDirectory.path: [oldestURL, excludedURL, explicitURL]
        ]))

        let plan = try planner.makePlan(
            device: device,
            preparedEpisodes: [],
            subscriptions: [subscription],
            podcastPlaylistLibrary: PodcastPlaylistLibrary(playlists: [playlist]),
            ejectAfterSync: false
        )

        guard let playlistAction = plan.actions.first(where: {
            if case .writePodcastPlaylist = $0 { return true }
            return false
        }), case .writePodcastPlaylist(_, let contents, let episodeCount) = playlistAction else {
            Issue.record("Expected a playlist write")
            return
        }
        #expect(episodeCount == 2)
        #expect(String(decoding: contents, as: UTF8.self) == """
        #EXTM3U
        Example Podcast\\2026.09.03-Explicit-(Example Podcast).mp3
        Example Podcast\\2026.09.01-Oldest-(Example Podcast).mp3

        """)
    }

    @Test
    func automaticEntriesReflectCleanupWithoutProtectingEveryEpisode() throws {
        let device = makeDevice()
        let subscription = makeSubscription()
        let managedDirectory = device.podcastDirectoryURL.appendingPathComponent(
            "Example Podcast",
            isDirectory: true
        )
        let olderURL = managedDirectory.appendingPathComponent(
            "2026.09.01-Older-(Example Podcast).mp3"
        )
        let newerURL = managedDirectory.appendingPathComponent(
            "2026.09.02-Newer-(Example Podcast).mp3"
        )
        let newestURL = managedDirectory.appendingPathComponent(
            "2026.09.03-Newest-(Example Podcast).mp3"
        )
        let latestURL = managedDirectory.appendingPathComponent(
            "2026.09.04-Latest-(Example Podcast).mp3"
        )
        let playlist = try PodcastPlaylist(
            name: "All Episodes",
            automaticRule: PodcastPlaylistAutomaticRule()
        )
        let planner = makeTestPlanner(deviceLibrary: StubDeviceLibrary(filesByDirectory: [
            managedDirectory.path: [olderURL, newerURL, newestURL, latestURL]
        ]))

        let plan = try planner.makePlan(
            device: device,
            preparedEpisodes: [],
            subscriptions: [subscription],
            cleanupPolicy: DeviceCleanupPolicy(maximumEpisodesPerPodcast: 3),
            podcastPlaylistLibrary: PodcastPlaylistLibrary(playlists: [playlist]),
            ejectAfterSync: false
        )

        #expect(plan.cleanupCandidates.map(\.targetURL) == [olderURL])
        guard let playlistAction = plan.actions.first(where: {
            if case .writePodcastPlaylist = $0 { return true }
            return false
        }), case .writePodcastPlaylist(_, let contents, let episodeCount) = playlistAction else {
            Issue.record("Expected a playlist write")
            return
        }
        #expect(episodeCount == 3)
        #expect(String(decoding: contents, as: UTF8.self).contains(newerURL.lastPathComponent))
        #expect(String(decoding: contents, as: UTF8.self).contains(newestURL.lastPathComponent))
        #expect(String(decoding: contents, as: UTF8.self).contains(latestURL.lastPathComponent))
        #expect(!String(decoding: contents, as: UTF8.self).contains(olderURL.lastPathComponent))
    }

    @Test
    func recentlyDownloadedEntryRemainsProtectedUntilTheUserRemovesIt() throws {
        let device = makeDevice()
        let subscription = makeSubscription()
        let managedDirectory = device.podcastDirectoryURL.appendingPathComponent(
            "Example Podcast",
            isDirectory: true
        )
        let olderURL = managedDirectory.appendingPathComponent(
            "2026.09.01-Older-(Example Podcast).mp3"
        )
        let newerURLs = (2...4).map { day in
            managedDirectory.appendingPathComponent(
                "2026.09.0\(day)-Episode \(day)-(Example Podcast).mp3"
            )
        }
        let olderEpisode = Episode(
            id: "older",
            subscriptionID: subscription.id,
            podcastTitle: subscription.title,
            title: "Older",
            publicationDate: ISO8601DateFormatter().date(from: "2026-09-01T00:00:00Z"),
            enclosureURL: URL(string: "https://example.com/older.mp3")!,
            sourceFeedURL: subscription.rssURL
        )
        let recentEntry = try #require(PodcastPlaylistEntry(episode: olderEpisode))
        let playlist = try PodcastPlaylist(
            name: "Recently Downloaded",
            automaticRule: PodcastPlaylistAutomaticRule(source: .recentlyDownloaded)
        )
        let planner = makeTestPlanner(deviceLibrary: StubDeviceLibrary(filesByDirectory: [
            managedDirectory.path: [olderURL] + newerURLs
        ]))

        let plan = try planner.makePlan(
            device: device,
            preparedEpisodes: [],
            subscriptions: [subscription],
            cleanupPolicy: DeviceCleanupPolicy(maximumEpisodesPerPodcast: 3),
            podcastPlaylistLibrary: PodcastPlaylistLibrary(
                playlists: [playlist],
                recentlyDownloadedEntries: [recentEntry]
            ),
            ejectAfterSync: false
        )

        #expect(plan.cleanupCandidates.isEmpty)
    }

    @Test
    func refusesToOverwritePlaylistThatSPMDoesNotOwn() throws {
        let device = makeDevice()
        let playlistURL = device.podcastDirectoryURL.appendingPathComponent("Commute.m3u")
        let preparedEpisode = makePreparedEpisode(
            id: "playlist-episode",
            title: "Playlist Episode",
            preparedFileName: "2026.09.07-Playlist Episode-(Example Podcast).mp3"
        )
        let entry = try #require(PodcastPlaylistEntry(episode: preparedEpisode.episode))
        let playlist = try PodcastPlaylist(name: "Commute", entries: [entry])
        let planner = makeTestPlanner(
            deviceLibrary: StubDeviceLibrary(filesByDirectory: [device.podcastDirectoryURL.path: [playlistURL]])
        )

        #expect(throws: PodcastPlaylistPlanningError.fileNameCollision(playlistURL)) {
            try planner.makePlan(
                device: device,
                preparedEpisodes: [preparedEpisode],
                subscriptions: [makeSubscription()],
                podcastPlaylistLibrary: PodcastPlaylistLibrary(playlists: [playlist]),
                ejectAfterSync: false
            )
        }
    }

    @Test
    func changingPlaylistFolderDoesNotTransferOwnershipByFileName() throws {
        let baseDevice = makeDevice()
        let device = DeviceInfo(
            name: baseDevice.name,
            rootURL: baseDevice.rootURL,
            podcastDirectoryURL: baseDevice.podcastDirectoryURL,
            playlistDirectoryURL: baseDevice.rootURL.appendingPathComponent("playlist_data", isDirectory: true)
        )
        let playlistURL = device.playlistDirectoryURL.appendingPathComponent("Commute.m3u")
        let preparedEpisode = makePreparedEpisode(
            id: "playlist-episode",
            title: "Playlist Episode",
            preparedFileName: "2026.09.07-Playlist Episode-(Example Podcast).mp3"
        )
        let entry = try #require(PodcastPlaylistEntry(episode: preparedEpisode.episode))
        let playlist = try PodcastPlaylist(name: "Commute", entries: [entry])
        let planner = makeTestPlanner(deviceLibrary: StubDeviceLibrary(filesByDirectory: [
            device.playlistDirectoryURL.path: [playlistURL],
        ]))

        #expect(throws: PodcastPlaylistPlanningError.fileNameCollision(playlistURL)) {
            try planner.makePlan(
                device: device,
                preparedEpisodes: [preparedEpisode],
                subscriptions: [makeSubscription()],
                podcastPlaylistLibrary: PodcastPlaylistLibrary(
                    playlists: [playlist],
                    deviceStates: [
                        device.id: PodcastPlaylistDeviceState(
                            ownedDeviceFileNames: ["Commute.m3u"]
                        ),
                    ]
                ),
                ejectAfterSync: false
            )
        }
    }

    @Test
    func changingPlaylistFolderReplacesThenRemovesPreviouslyOwnedPlaylist() throws {
        let baseDevice = makeDevice()
        let device = DeviceInfo(
            name: baseDevice.name,
            rootURL: baseDevice.rootURL,
            podcastDirectoryURL: baseDevice.podcastDirectoryURL,
            playlistDirectoryURL: baseDevice.rootURL.appendingPathComponent("playlist_data", isDirectory: true)
        )
        let oldPlaylistURL = device.podcastDirectoryURL.appendingPathComponent("Commute.m3u")
        let newPlaylistURL = device.playlistDirectoryURL.appendingPathComponent("Commute.m3u")
        let preparedEpisode = makePreparedEpisode(
            id: "playlist-episode",
            title: "Playlist Episode",
            preparedFileName: "2026.09.07-Playlist Episode-(Example Podcast).mp3"
        )
        let entry = try #require(PodcastPlaylistEntry(episode: preparedEpisode.episode))
        let playlist = try PodcastPlaylist(name: "Commute", entries: [entry])
        let planner = makeTestPlanner(deviceLibrary: StubDeviceLibrary(filesByDirectory: [
            device.podcastDirectoryURL.path: [oldPlaylistURL],
        ]))

        let plan = try planner.makePlan(
            device: device,
            preparedEpisodes: [preparedEpisode],
            subscriptions: [makeSubscription()],
            podcastPlaylistLibrary: PodcastPlaylistLibrary(
                playlists: [playlist],
                deviceStates: [
                    device.id: PodcastPlaylistDeviceState(
                        ownedDeviceFileNames: ["Commute.m3u"],
                        playlistDirectoryPath: "music"
                    ),
                ]
            ),
            ejectAfterSync: false
        )

        let writeIndex = try #require(plan.actions.firstIndex(where: {
            guard case .writePodcastPlaylist(let destinationURL, _, _) = $0 else { return false }
            return destinationURL == newPlaylistURL
        }))
        let removalIndex = try #require(plan.actions.firstIndex(of: .deleteRelocatedPodcastPlaylist(
            targetURL: oldPlaylistURL,
            playlistDirectoryURL: device.podcastDirectoryURL
        )))
        #expect(writeIndex < removalIndex)
    }

    @Test
    func refusesCaseVariantOfPlaylistThatSPMDoesNotOwn() throws {
        let device = makeDevice()
        let existingURL = device.podcastDirectoryURL.appendingPathComponent("COMMUTE.M3U")
        let requestedURL = device.podcastDirectoryURL.appendingPathComponent("Commute.m3u")
        let preparedEpisode = makePreparedEpisode(
            id: "playlist-episode",
            title: "Playlist Episode",
            preparedFileName: "2026.09.07-Playlist Episode-(Example Podcast).mp3"
        )
        let entry = try #require(PodcastPlaylistEntry(episode: preparedEpisode.episode))
        let playlist = try PodcastPlaylist(name: "Commute", entries: [entry])
        let planner = makeTestPlanner(
            deviceLibrary: StubDeviceLibrary(filesByDirectory: [device.podcastDirectoryURL.path: [existingURL]])
        )

        #expect(throws: PodcastPlaylistPlanningError.fileNameCollision(requestedURL)) {
            try planner.makePlan(
                device: device,
                preparedEpisodes: [preparedEpisode],
                subscriptions: [makeSubscription()],
                podcastPlaylistLibrary: PodcastPlaylistLibrary(playlists: [playlist]),
                ejectAfterSync: false
            )
        }
    }

    @Test
    func playlistMemberIsKeptInAdditionToAutomaticRetentionLimit() throws {
        let device = makeDevice()
        let subscription = makeSubscription()
        let managedDirectory = device.podcastDirectoryURL.appendingPathComponent("Example Podcast", isDirectory: true)
        let protectedEpisode = Episode(
            id: "protected",
            subscriptionID: subscription.id,
            podcastTitle: subscription.title,
            title: "Protected Episode",
            publicationDate: ISO8601DateFormatter().date(from: "2026-01-01T00:00:00Z"),
            enclosureURL: URL(string: "https://example.com/protected.mp3")!,
            sourceFeedURL: subscription.rssURL
        )
        let protectedURL = managedDirectory.appendingPathComponent(
            EpisodeFileName.fileName(for: protectedEpisode, fileExtension: "mp3")
        )
        let unprotectedURLs = (2...4).map { day in
            managedDirectory.appendingPathComponent(
                "2026.01.0\(day)-Unprotected Episode \(day)-(Example Podcast).mp3"
            )
        }
        let incoming = makePreparedEpisode(
            id: "incoming",
            title: "Incoming Episode",
            preparedFileName: "2026.01.03-Incoming Episode-(Example Podcast).mp3"
        )
        let entry = try #require(PodcastPlaylistEntry(episode: protectedEpisode))
        let playlist = try PodcastPlaylist(name: "Keep", entries: [entry])
        let playlistURL = device.podcastDirectoryURL.appendingPathComponent("Keep.m3u")
        let playlistLibrary = PodcastPlaylistLibrary(
            playlists: [playlist],
            deviceStates: [
                device.id: PodcastPlaylistDeviceState(ownedDeviceFileNames: ["Keep.m3u"]),
            ]
        )
        let planner = makeTestPlanner(deviceLibrary: StubDeviceLibrary(filesByDirectory: [
            managedDirectory.path: [protectedURL] + unprotectedURLs,
            device.podcastDirectoryURL.path: [playlistURL],
        ]))

        let plan = try planner.makePlan(
            device: device,
            preparedEpisodes: [incoming],
            subscriptions: [subscription],
            cleanupPolicy: DeviceCleanupPolicy(maximumEpisodesPerPodcast: 3),
            podcastPlaylistLibrary: playlistLibrary,
            ejectAfterSync: false
        )

        #expect(plan.cleanupCandidates.map(\.targetURL) == [unprotectedURLs[0]])
        #expect(!plan.actions.contains(.deleteFromDevice(targetURL: protectedURL, fileSizeBytes: 1)))
        #expect(plan.playlistProtectedCleanupCandidates.map(\.targetURL) == [protectedURL])
        #expect(plan.playlistProtectedCleanupCandidates.first?.episode.id == protectedEpisode.id)
        #expect(plan.playlistProtectedCleanupCandidates.first?.playlistNames == ["Keep"])

        let deletionPlan = try planner.makePlan(
            device: device,
            preparedEpisodes: [incoming],
            subscriptions: [subscription],
            cleanupPolicy: DeviceCleanupPolicy(maximumEpisodesPerPodcast: 3),
            selectedPlaylistProtectedDeletionTargets: [protectedURL],
            podcastPlaylistLibrary: playlistLibrary,
            ejectAfterSync: false
        )

        #expect(deletionPlan.playlistProtectedCleanupCandidates.map(\.targetURL) == [protectedURL])
        #expect(deletionPlan.actions.contains(
            .deleteFromDevice(targetURL: protectedURL, fileSizeBytes: 1)
        ))
        #expect(deletionPlan.actions.contains(.deleteEmptyPodcastPlaylist(targetURL: playlistURL)))
        #expect(!deletionPlan.actions.contains(where: {
            if case .writePodcastPlaylist = $0 { return true }
            return false
        }))
    }

    @Test
    func doesNotDeleteTombstonedFileNameReusedByActivePlaylist() throws {
        let device = makeDevice()
        let preparedEpisode = makePreparedEpisode(
            id: "playlist-episode",
            title: "Playlist Episode",
            preparedFileName: "2026.09.07-Playlist Episode-(Example Podcast).mp3"
        )
        let entry = try #require(PodcastPlaylistEntry(episode: preparedEpisode.episode))
        let playlist = try PodcastPlaylist(name: "Commute", entries: [entry])
        let playlistURL = device.podcastDirectoryURL.appendingPathComponent("Commute.m3u")
        let library = PodcastPlaylistLibrary(
            playlists: [playlist],
            deviceStates: [
                device.id: PodcastPlaylistDeviceState(
                    ownedDeviceFileNames: ["Commute.m3u"],
                    pendingDeletedDeviceFileNames: ["Commute.m3u"]
                )
            ]
        )
        let planner = makeTestPlanner(
            deviceLibrary: StubDeviceLibrary(filesByDirectory: [device.podcastDirectoryURL.path: [playlistURL]])
        )

        let plan = try planner.makePlan(
            device: device,
            preparedEpisodes: [preparedEpisode],
            subscriptions: [makeSubscription()],
            podcastPlaylistLibrary: library,
            ejectAfterSync: false
        )

        #expect(plan.actions.contains(where: { if case .writePodcastPlaylist = $0 { true } else { false } }))
        #expect(!plan.actions.contains(.deletePodcastPlaylist(targetURL: playlistURL)))
    }

    enum ExistingPlaylist: CaseIterable {
        case identical, changed, reordered, missing, unreadable, unowned
    }

    @Test(arguments: [true, false], ExistingPlaylist.allCases)
    func onlySkipsVerifiedUnchangedOwnedPlaylists(
        automatic: Bool,
        existing: ExistingPlaylist
    ) throws {
        let device = makeDevice()
        let subscription = makeSubscription()
        let directory = device.podcastDirectoryURL.appending(path: "Example Podcast")
        let episodes = [2, 1].map { day in
            Episode(
                id: "episode-\(day)",
                subscriptionID: subscription.id,
                podcastTitle: subscription.title,
                title: "Episode \(day)",
                publicationDate: ISO8601DateFormatter().date(from: "2026-09-0\(day)T00:00:00Z"),
                enclosureURL: URL(string: "https://example.com/\(day).mp3")!,
                sourceFeedURL: subscription.rssURL
            )
        }
        let audioURLs = episodes.map {
            directory.appending(path: EpisodeFileName.fileStem(for: $0) + ".mp3")
        }
        let playlist = try PodcastPlaylist(
            name: "Commute",
            entries: automatic ? [] : episodes.compactMap(PodcastPlaylistEntry.init),
            automaticRule: automatic ? PodcastPlaylistAutomaticRule(
                source: .selectedPodcasts([subscription.id]), maximumEpisodeCount: 3
            ) : nil
        )
        let playlistURL = device.playlistDirectoryURL.appending(path: playlist.deviceFileName)
        let contents = try M3UPlaylistEncoder().encode(
            fileURLs: audioURLs, relativeTo: device.playlistDirectoryURL, on: device
        )
        let reorderedContents = try M3UPlaylistEncoder().encode(
            fileURLs: audioURLs.reversed(), relativeTo: device.playlistDirectoryURL, on: device
        )
        let planner = makeTestPlanner(
            deviceLibrary: StubDeviceLibrary(filesByDirectory: [
                directory.path: audioURLs,
                device.playlistDirectoryURL.path: existing == .missing ? [] : [playlistURL],
            ]),
            storageInspector: TestSyncStorageInspector(availableBytes: existing == .identical ? 0 : .max),
            readPlaylistContents: { url in
                #expect(url == playlistURL)
                switch existing {
                case .identical: return contents
                case .changed: return Data("#EXTM3U\nold-episode.mp3\n".utf8)
                case .reordered: return reorderedContents
                case .unreadable: throw CocoaError(.fileReadNoPermission)
                case .missing, .unowned:
                    Issue.record("Missing or unowned playlists must not be read")
                    return contents
                }
            }
        )
        let library = PodcastPlaylistLibrary(
            playlists: [playlist],
            deviceStates: [device.id: PodcastPlaylistDeviceState(
                ownedDeviceFileNames: existing == .unowned ? [] : [playlist.deviceFileName]
            )]
        )
        if existing == .unowned {
            #expect(throws: PodcastPlaylistPlanningError.fileNameCollision(playlistURL)) {
                try planner.makePlan(
                    device: device, preparedEpisodes: [], subscriptions: [subscription],
                    podcastPlaylistLibrary: library, ejectAfterSync: false
                )
            }
            return
        }
        let plan = try planner.makePlan(
            device: device, preparedEpisodes: [], subscriptions: [subscription],
            podcastPlaylistLibrary: library, ejectAfterSync: false
        )
        if existing == .identical {
            #expect(plan.actions.isEmpty)
            #expect(plan.writtenPodcastPlaylistFileNames.isEmpty)
            #expect(plan.unchangedPodcastPlaylistFileNames == [playlist.deviceFileName])
        } else {
            #expect(plan.actions == [.writePodcastPlaylist(
                destinationURL: playlistURL, contents: contents, episodeCount: 2
            )])
            #expect(plan.unchangedPodcastPlaylistFileNames.isEmpty)
        }
        #expect(plan.ownedPodcastPlaylistFileNamesAfterSync == [playlist.deviceFileName])
        // Skipping the playlist write must retain scoped cleanup for its media.
        #expect(Set(plan.metadataCleanupTargets) == Set(audioURLs))
    }

    private func makeDevice() -> DeviceInfo {
        DeviceInfo(
            name: "SPM Test MP3 Player",
            rootURL: URL(fileURLWithPath: "/Volumes/SPM-TEST-PLAYER", isDirectory: true),
            podcastDirectoryURL: URL(fileURLWithPath: "/Volumes/SPM-TEST-PLAYER/music", isDirectory: true)
        )
    }

    private func makeSubscription() -> PodcastSubscription {
        PodcastSubscription(
            id: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!,
            title: "Example Podcast",
            rssURL: URL(string: "https://example.com/feed.xml")!
        )
    }

    private func makePreparedEpisode(id: String, title: String, preparedFileName: String) -> PreparedEpisode {
        let episode = Episode(
            id: id,
            subscriptionID: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!,
            podcastTitle: "Example Podcast",
            title: title,
            publicationDate: Date(timeIntervalSince1970: TimeInterval(Int.random(in: 1...10))),
            enclosureURL: URL(string: "https://cdn.example.com/\(preparedFileName)")!,
            sourceFeedURL: URL(string: "https://example.com/feed.xml")!
        )

        return PreparedEpisode(
            episode: episode,
            sourceFileURL: URL(fileURLWithPath: "/tmp/\(preparedFileName)", isDirectory: false),
            preparedFileURL: URL(fileURLWithPath: "/tmp/\(preparedFileName)", isDirectory: false),
            preparationAction: .passthroughMP3
        )
    }

}

private struct StubDeviceLibrary: DeviceLibraryInspecting {
    let filesByDirectory: [String: [URL]]
    let directoriesByDirectory: [String: [URL]]

    init(filesByDirectory: [String: [URL]], directoriesByDirectory: [String: [URL]] = [:]) {
        self.filesByDirectory = filesByDirectory
        self.directoriesByDirectory = directoriesByDirectory
    }

    func files(in directoryURL: URL) throws -> [URL] {
        filesByDirectory[directoryURL.standardizedFileURL.path] ?? []
    }

    func directories(in directoryURL: URL) throws -> [URL] {
        let directoryPath = directoryURL.standardizedFileURL.path
        if let directories = directoriesByDirectory[directoryPath] {
            return directories
        }
        return filesByDirectory.keys.compactMap { path in
            let childURL = URL(fileURLWithPath: path, isDirectory: true)
            return childURL.deletingLastPathComponent().standardizedFileURL == directoryURL.standardizedFileURL
                ? childURL
                : nil
        }
    }
}

private final class CountingPlannerDeviceLibrary: DeviceLibraryInspecting, @unchecked Sendable {
    private(set) var directoryRequestCount = 0
    private(set) var recursiveFileRequestCount = 0
    private(set) var directFileRequestCount = 0

    func files(in directoryURL: URL) throws -> [URL] {
        directFileRequestCount += 1
        return []
    }

    func directories(in directoryURL: URL) throws -> [URL] {
        directoryRequestCount += 1
        return []
    }

    func recursiveFiles(in directoryURL: URL) throws -> [URL] {
        recursiveFileRequestCount += 1
        return []
    }
}
