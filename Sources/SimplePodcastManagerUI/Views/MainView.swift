import AppKit
import SwiftUI
import UniformTypeIdentifiers
import SimplePodcastManagerCore

struct PodcastEditorPresentation: Identifiable {
    let id = UUID()
    let draft: PodcastDraft

    init(draft: PodcastDraft) {
        self.draft = draft
    }

    init(subscription: PodcastSubscription) {
        self.draft = PodcastDraft(subscription: subscription)
    }
}

public struct MainView: View {
    private static let playlistDeviceEpisodeIDPrefix = "device-file::"

    @State private var viewModel: MainViewModel
    @State private var deviceViewModel: DeviceViewModel
    @State private var deviceLibraryViewModel: DeviceLibraryViewModel
    @State private var podcastPreviewViewModel: PodcastPreviewViewModel
    @State private var preparationPreviewViewModel: PreparationPreviewViewModel
    @State private var automaticDownloadViewModel: AutomaticDownloadViewModel
    @State private var podcastActivityViewModel: PodcastActivityViewModel
    @State private var podcastPlaylistViewModel: PodcastPlaylistViewModel
    @State private var podcastPlaylistPresentationViewModel: PodcastPlaylistPresentationViewModel
    @State private var removedEpisodeHistoryViewModel: RemovedEpisodeHistoryViewModel
    @State private var syncPlanViewModel: SyncPlanViewModel
    @State private var syncExecutionViewModel: SyncExecutionViewModel
    private let devicePodcastConfigurationService = DevicePodcastConfigurationService()
    private let devicePodcastDirectoryMigrationService = DevicePodcastDirectoryMigrationService()
    private let startupEpisodeStateStore: any EpisodeStateLoading
    private let startupPerformanceTracker = StartupPerformanceTracker()
    private let automaticallyChecksForUpdates: Binding<Bool>?
    private let appearancePreference: Binding<AppearancePreference>?
    @State private var selectedPodcastID = PodcastSelectionPolicy.initialSelection
    @State private var podcastEpisodeDownloadPresentation: PodcastEpisodeDownloadPresentation?
    @State private var selectedPlaylistID: PodcastPlaylist.ID?
    @State private var libraryMode = PodcastLibraryMode.podcasts
    @State private var podcastRefreshStatus: PodcastRefreshStatus?
    @State private var downloadedEpisodesForCurrentSummary: [PodcastRefreshEpisodeDetail] = []
    @State private var activeAutomaticDownloadOperations = 0
    @State private var podcastEditorPresentation: PodcastEditorPresentation?
    @State private var podcastPlaylistEditorPresentation: PodcastPlaylistEditorPresentation?
    @State private var pendingPodcastPlaylistDeletion: PodcastPlaylist?
    @State private var pendingPlaylistDownload: PendingPlaylistDownload?
    @State private var pendingPlaylistSyncDownload: PodcastPlaylistSyncPreflight?
    @State private var activePlaylistSyncDownload: PodcastPlaylistSyncPreflight?
    @State private var pendingPlaylistSyncDownloadFailure: PodcastPlaylistSyncDownloadFailure?
    @State private var pendingPlaylistLocalDownloadDeletion: PendingPlaylistEpisodeAction?
    @State private var pendingPlaylistDeviceRemoval: PendingPlaylistEpisodeAction?
    @State private var pendingPodcastDeletionConfirmation: PodcastDeletionConfirmation?
    @State private var isShowingSettings = false
    @State private var isShowingSyncDialog = false
    @State private var isEjectAfterSyncEnabled = true
    @State private var isDeleteDownloadedAfterSyncEnabled = true
    @State private var isShowingDeviceDetails = false
    @State private var expandedEpisodeIDs: Set<String> = []
    @State private var expandedDescriptionPodcastIDs: Set<UUID> = []
    @State private var manuallySelectedDeletionTargets: Set<URL> = []
    @State private var replacementTargets: Set<URL> = []
    @State private var cleanupReview = SyncCleanupReview()
    @State private var excludedCleanupDeletionTargets: Set<URL> = []
    @State private var selectedPlaylistProtectedDeletionTargets: Set<URL> = []
    @State private var selectedOtherAudioDeletionTargets: Set<URL> = []
    @State private var isShowingOtherAudioReview = false
    @State private var episodeStateLoadError: String?
    @State private var settingsRestoreRevision = 0
    @State private var isRestoringAppData = false
    @State private var appDataMessage: String?
    @State private var opmlImportPreview: OPMLSubscriptionImportPreview?
    @State private var insecureDownloadEpisode: Episode?
    @State private var insecureDownloadQueue: [Episode] = []
    @State private var pendingPlaylistAdditionAfterInsecureDownload: PendingPlaylistDownload?
    @State private var temporarilyAllowedInsecureArtworkURLs: Set<URL> = []
    @State private var deviceTopologyRefreshTask: Task<Void, Never>?

    public init(
        viewModel: MainViewModel,
        automaticallyChecksForUpdates: Binding<Bool>? = nil,
        appearancePreference: Binding<AppearancePreference>? = nil,
        startupEpisodeStateStore: any EpisodeStateLoading = SQLiteEpisodeStore.shared
    ) {
        let podcastPreviewViewModel = PodcastPreviewViewModel()
        let preparationPreviewViewModel = PreparationPreviewViewModel()
        let automaticDownloadViewModel = AutomaticDownloadViewModel()
        let podcastActivityViewModel = PodcastActivityViewModel()
        let podcastPlaylistViewModel = PodcastPlaylistViewModel()
        self._viewModel = State(initialValue: viewModel)
        self._isEjectAfterSyncEnabled = State(
            initialValue: viewModel.settings.ejectDeviceAfterSync
        )
        self._isDeleteDownloadedAfterSyncEnabled = State(
            initialValue: viewModel.settings.deleteDownloadedEpisodesAfterSync
        )
        self._deviceViewModel = State(initialValue: DeviceViewModel())
        self._deviceLibraryViewModel = State(initialValue: DeviceLibraryViewModel())
        self._podcastPreviewViewModel = State(initialValue: podcastPreviewViewModel)
        self._preparationPreviewViewModel = State(initialValue: preparationPreviewViewModel)
        self._automaticDownloadViewModel = State(initialValue: automaticDownloadViewModel)
        self._podcastActivityViewModel = State(initialValue: podcastActivityViewModel)
        self._podcastPlaylistViewModel = State(initialValue: podcastPlaylistViewModel)
        self._podcastPlaylistPresentationViewModel = State(
            initialValue: PodcastPlaylistPresentationViewModel()
        )
        self._removedEpisodeHistoryViewModel = State(initialValue: RemovedEpisodeHistoryViewModel())
        self._syncPlanViewModel = State(initialValue: SyncPlanViewModel())
        self._syncExecutionViewModel = State(initialValue: SyncExecutionViewModel())
        self.automaticallyChecksForUpdates = automaticallyChecksForUpdates
        self.appearancePreference = appearancePreference
        self.startupEpisodeStateStore = startupEpisodeStateStore
    }

    private var contentWithSheets: some View {
        VStack(alignment: .leading, spacing: 16) {
            deviceSection

            if viewModel.hasPodcasts
                || !podcastPlaylistViewModel.playlists.isEmpty {
                librarySection
                    .disabled(!hasLoadedEpisodeState)
            } else {
                VStack(spacing: 16) {
                    ContentUnavailableView(
                        "No Podcasts Yet",
                        systemImage: "dot.radiowaves.left.and.right",
                        description: Text("Add a podcast to start building your sync list.")
                    )

                    Button("Add Podcast", systemImage: "plus") {
                        presentNewPodcastEditor()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if let applicationErrorMessage {
                Text(applicationErrorMessage)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }

            if let appDataMessage {
                Text(appDataMessage)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

        }
        .disabled(isRestoringAppData)
        .padding(.horizontal, 20)
        .padding(.bottom, 20)
        .padding(.top, 8)
        .frame(minWidth: 720, minHeight: 460)
        .overlay {
            if let opmlImportPreview {
                ZStack {
                    Color.black.opacity(0.3)
                        .ignoresSafeArea()
                        .contentShape(Rectangle())

                    OPMLImportReviewView(
                        preview: opmlImportPreview,
                        onCancel: { self.opmlImportPreview = nil },
                        onImport: { try importOPMLSubscriptions(opmlImportPreview) }
                    )
                    .background(Color(NSColor.windowBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .shadow(radius: 18)
                    .padding(24)
                }
            }
        }
        .task {
            if !viewModel.hasLoadedConfiguration {
                await viewModel.load()
                appearancePreference?.wrappedValue = viewModel.settings.appearancePreference
                startupPerformanceTracker.mark("configuration loaded")
            }
            loadSyncPreferences()
            async let cachedPreview: Void = loadCachedPodcastPreviewForStartup()
            async let persistedState: Void = loadPersistedEpisodeStateForStartup()
            async let playlists: Void = podcastPlaylistViewModel.load()
            async let devices: Void = loadDevicesForStartup()
            _ = await (cachedPreview, persistedState, playlists)
            if selectedPlaylistID == nil {
                selectedPlaylistID = podcastPlaylistViewModel.playlists.first?.id
            }

            async let refreshedFeeds: Void = refreshPodcastsForStartup()
            await devices
            let episodesBeforeScan = podcastPreviewViewModel.allEpisodes
            async let deviceLibrary: Void = refreshDeviceLibrary()
            _ = await (refreshedFeeds, deviceLibrary)
            // The concurrent scan may have indexed cached titles before RSS refresh finished.
            if deviceLibraryViewModel.managedInventory != nil,
               episodesBeforeScan != podcastPreviewViewModel.allEpisodes {
                deviceLibraryViewModel.rebuildFileIndex(
                    subscriptions: viewModel.podcastSubscriptions,
                    episodes: viewModel.podcastSubscriptions.flatMap { allEpisodes(for: $0) },
                    downloads: preparationPreviewViewModel.downloadedEpisodes
                )
                rebuildSyncPlan()
            }
            startupPerformanceTracker.mark("background startup work complete")
        }
        .sheet(item: $podcastEpisodeDownloadPresentation) { presentation in
            PodcastEpisodeDownloadView(
                presentation: presentation,
                downloadedIDs: Set(presentation.episodes.filter {
                    preparationPreviewViewModel.preparedEpisode(for: $0) != nil
                }.map(\.id)),
                queuedIDs: Set(presentation.episodes.filter {
                    preparationPreviewViewModel.isPreparing($0)
                }.map(\.id)),
                onDownload: { episodes in
                    podcastEpisodeDownloadPresentation = nil
                    downloadEpisodes(episodes)
                }
            )
        }
        .sheet(item: $podcastEditorPresentation) { presentation in
            PodcastEditorView(
                title: presentation.draft.id == nil ? "Add Podcast" : "Edit Podcast",
                draft: presentation.draft,
                existingSubscriptions: viewModel.podcastSubscriptions
            ) { updatedDraft in
                try await savePodcast(updatedDraft)
            }
        }
        .sheet(item: $podcastPlaylistEditorPresentation) { presentation in
            PodcastPlaylistEditorView(
                title: presentation.playlistID == nil
                    ? "New Playlist"
                    : "Edit Playlist",
                initialName: presentation.initialName,
                initialIcon: presentation.initialIcon,
                playlistID: presentation.playlistID,
                initialAutomaticRule: presentation.automaticRule,
                podcasts: viewModel.podcastSubscriptions
            ) { name, icon, automaticRule in
                if let playlistID = presentation.playlistID {
                    try podcastPlaylistViewModel.updatePlaylist(
                        id: playlistID,
                        name: name,
                        icon: icon,
                        automaticRule: automaticRule
                    )
                } else {
                    selectedPlaylistID = try podcastPlaylistViewModel.createPlaylist(
                        named: name,
                        icon: icon,
                        automaticRule: automaticRule
                    )
                    libraryMode = .playlists
                }
                rebuildSyncPlan()
            }
        }
        .sheet(isPresented: $isShowingSettings) {
            SettingsView(
                settings: viewModel.settings,
                restoreRevision: settingsRestoreRevision,
                selectedDeviceName: deviceViewModel.selectedDevice?.name,
                selectedDeviceRootURL: deviceViewModel.selectedDevice?.rootURL,
                podcastDirectoryPath: selectedDevicePodcastDirectoryPath,
                playlistDirectoryPath: selectedDevicePlaylistDirectoryPath,
                automaticallyChecksForUpdates: automaticallyChecksForUpdates?.wrappedValue,
                shouldConfirmPodcastDirectoryCreation: { updatedPodcastDirectoryPath in
                    try shouldConfirmPodcastDirectoryCreation(updatedPodcastDirectoryPath)
                },
                shouldConfirmPlaylistDirectoryCreation: { updatedPlaylistDirectoryPath in
                    try shouldConfirmPlaylistDirectoryCreation(updatedPlaylistDirectoryPath)
                },
                makePodcastDirectoryMigrationPlan: { updatedPodcastDirectoryPath in
                    try makePodcastDirectoryMigrationPlan(updatedPodcastDirectoryPath)
                },
                onSave: { updatedSettings, updatedPodcastDirectoryPath, updatedPlaylistDirectoryPath, migrationPlan in
                    try saveSettings(
                        updatedSettings,
                        podcastDirectoryPath: updatedPodcastDirectoryPath,
                        playlistDirectoryPath: updatedPlaylistDirectoryPath,
                        migrationPlan: migrationPlan
                    )
                },
                onAppearancePreferencePreview: { preference in
                    appearancePreference?.wrappedValue = preference
                },
                onAutomaticallyChecksForUpdatesChange: { isEnabled in
                    automaticallyChecksForUpdates?.wrappedValue = isEnabled
                },
                onBackUpAppData: exportAppData,
                canRestoreAppData: canRestoreAppData,
                onRestoreAppData: importAppData
            )
        }
        .sheet(isPresented: $isShowingSyncDialog) {
            syncDialog
        }
        .sheet(
            isPresented: $isShowingOtherAudioReview,
            onDismiss: finishOtherAudioReviewPresentation
        ) {
            otherAudioReviewSheet
        }
    }

    public var body: some View {
        contentWithSheets
        .onReceive(NotificationCenter.default.publisher(for: .simplePodcastManagerAddPodcast)) { _ in
            presentNewPodcastEditor()
        }
        .onReceive(NotificationCenter.default.publisher(for: .simplePodcastManagerAddPlaylist)) { _ in
            presentNewPlaylistEditor()
        }
        .onReceive(NotificationCenter.default.publisher(for: .simplePodcastManagerOpenSettings)) { _ in
            isShowingSettings = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .simplePodcastManagerExportSubscriptions)) { _ in
            exportOPMLSubscriptions()
        }
        .onReceive(NotificationCenter.default.publisher(for: .simplePodcastManagerImportSubscriptions)) { _ in
            openOPMLSubscriptionImport()
        }
        .onReceive(NotificationCenter.default.publisher(for: .simplePodcastManagerShowPodcasts)) { _ in
            libraryMode = .podcasts
        }
        .onReceive(NotificationCenter.default.publisher(for: .simplePodcastManagerShowPlaylists)) { _ in
            libraryMode = .playlists
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didMountNotification)) { _ in
            handleDeviceTopologyChange()
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didUnmountNotification)) { _ in
            handleDeviceTopologyChange()
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didRenameVolumeNotification)) { _ in
            handleDeviceTopologyChange()
        }
        .onChange(of: deviceViewModel.selectedDevice?.id) { previousDeviceID, selectedDeviceID in
            if previousDeviceID != selectedDeviceID {
                isShowingOtherAudioReview = false
            }
        }
        .onDisappear {
            deviceTopologyRefreshTask?.cancel()
            deviceLibraryViewModel.cancelAllWork()
            syncPlanViewModel.cancelPlanning()
        }
        .alert(
            pendingPodcastDeletionConfirmation?.title ?? "",
            isPresented: Binding(
                get: { pendingPodcastDeletionConfirmation != nil },
                set: { if !$0 { pendingPodcastDeletionConfirmation = nil } }
            ),
            presenting: pendingPodcastDeletionConfirmation
        ) { confirmation in
            Button(confirmation.cancelButtonTitle, role: .cancel) {}
            Button(confirmation.deleteButtonTitle, role: .destructive) {
                confirmPodcastDeletion(confirmation)
            }
        } message: { confirmation in
            Text(confirmation.message)
        }
        .modifier(PodcastPlaylistAlertsModifier(
            pendingPlaylistDeletion: $pendingPodcastPlaylistDeletion,
            pendingDownload: $pendingPlaylistDownload,
            pendingSyncDownload: $pendingPlaylistSyncDownload,
            pendingSyncDownloadFailure: $pendingPlaylistSyncDownloadFailure,
            pendingLocalDownloadDeletion: $pendingPlaylistLocalDownloadDeletion,
            pendingDeviceRemoval: $pendingPlaylistDeviceRemoval,
            onDeletePlaylist: deletePodcastPlaylist,
            onDownloadAndAdd: downloadAndAddToPlaylist,
            onDownloadAndContinueSync: downloadPlaylistEpisodesAndContinueSync,
            onRemoveFromPlaylistAndContinueSync: removeUnavailablePlaylistEpisodesAndContinueSync,
            onContinueSyncWithoutDownload: presentSyncDialog,
            onDeleteLocalDownload: { deleteLocalDownloadAndPlaylistMembership($0.episode) },
            onRemoveFromDevice: { request in
                if let deviceFileURL = request.deviceFileURL {
                    toggleDeletionSelection(for: deviceFileURL)
                }
            }
        ))
        .alert(
            "Allow Insecure Download?",
            isPresented: Binding(
                get: { insecureDownloadEpisode != nil },
                set: { if !$0 { insecureDownloadEpisode = nil } }
            ),
            presenting: insecureDownloadEpisode
        ) { episode in
            Button("Cancel", role: .cancel) {
                finishInsecureDownloadPrompt()
            }
            Button("Download Once") {
                retryInsecureDownload(episode, alwaysAllow: false)
            }
            Button("Always Allow", role: .destructive) {
                retryInsecureDownload(episode, alwaysAllow: true)
            }
        } message: { episode in
            Text("Some files for “\(episode.title)” are only available over unencrypted HTTP. The audio or artwork could be intercepted or changed in transit. Simple Podcast Manager tried HTTPS first.")
        }
    }

    private var globalDownloadStatusText: String {
        let count = preparationPreviewViewModel.preparingEpisodeCount
        return DownloadStatusPresentation.text(
            count: count,
            isAutomatic: podcastRefreshStatus?.isActive == true
                || activeAutomaticDownloadOperations > 0
        )
    }

    private var deviceSection: some View {
        DeviceSectionView(
            viewModel: deviceViewModel,
            isShowingDetails: $isShowingDeviceDetails,
            libraryErrorMessage: deviceLibraryViewModel.lastErrorMessage,
            downloadStatusText: preparationPreviewViewModel.isPreparing
                ? globalDownloadStatusText
                : nil,
            deviceSelection: deviceSelectionBinding,
            onDisconnect: {
                Task {
                    await deviceViewModel.disconnectSelectedDevice()
                    await refreshDeviceLibrary()
                }
            },
            onRefresh: {
                Task {
                    await deviceViewModel.refresh()
                    await refreshDeviceLibrary()
                }
            },
            syncControls: {
                if viewModel.hasPodcasts, deviceViewModel.selectedDevice != nil {
                    syncControlsRow
                }
            },
            otherAudio: { otherAudioSection }
        )
    }

    private var librarySection: some View {
        HSplitView {
            librarySidebar
                .frame(minWidth: 220, idealWidth: 260, maxWidth: 300)
            Group {
                if libraryMode == .playlists {
                    podcastPlaylistDetailSection
                } else {
                    episodeDetailSection
                }
            }
                .frame(minWidth: 420)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(NSColor.controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder
    private var librarySidebar: some View {
        if libraryMode == .playlists {
            PodcastPlaylistSidebarView(
                playlists: podcastPlaylistViewModel.playlists,
                libraryMode: $libraryMode,
                selectedPlaylistID: $selectedPlaylistID,
                onAdd: presentNewPlaylistEditor,
                onEdit: { playlist in
                    podcastPlaylistEditorPresentation = PodcastPlaylistEditorPresentation(playlist: playlist)
                },
                onDelete: { playlist in
                    pendingPodcastPlaylistDeletion = playlist
                },
                episodeCounts: podcastPlaylistPresentationViewModel.presentation
                    .episodeCountsByPlaylistID
            )
        } else {
            podcastSidebar
        }
    }

    private var podcastSidebar: some View {
        PodcastSidebarView(
            subscriptions: viewModel.podcastSubscriptions,
            libraryMode: $libraryMode,
            selectedPodcastID: $selectedPodcastID,
            sortOrder: Binding(
                get: { viewModel.settings.podcastSortOrder },
                set: { updatedSortOrder in
                    guard updatedSortOrder != viewModel.settings.podcastSortOrder else { return }
                    var updatedSettings = viewModel.settings
                    updatedSettings.podcastSortOrder = updatedSortOrder
                    viewModel.replaceSettings(updatedSettings)
                }
            ),
            isRefreshing: podcastRefreshStatus?.isActive == true,
            refreshStatus: podcastRefreshStatus,
            refreshProgress: podcastPreviewViewModel.refreshProgress,
            episodeCount: { allEpisodes(for: $0).count },
            newEpisodeCount: { subscription in
                guard podcastRefreshStatus?.isActive != true else { return 0 }
                return subscription.isEnabled
                    ? podcastActivityViewModel.newEpisodeCount(for: subscription.id)
                    : 0
            },
            isInactive: { subscription in
                subscription.isEnabled
                    && viewModel.settings.inactivePodcastThreshold != .off
                    && podcastActivityViewModel.isInactive(
                    subscriptionID: subscription.id,
                    threshold: viewModel.settings.inactivePodcastThreshold
                )
            },
            newestPublicationDate: { podcastActivityViewModel.newestPublicationDate(for: $0.id) },
            hasPodcastIssue: { !podcastIssues(for: $0).isEmpty },
            artworkURL: { artworkURL(for: $0) },
            allowsInsecureArtwork: { allowsInsecureArtwork(for: $0) },
            onAdd: {
                presentNewPodcastEditor()
            },
            onRefresh: { Task { await refreshAllContent() } },
            onRefreshSubscription: { subscription in
                Task { await refreshContent(for: subscription) }
            },
            onEdit: { subscription in
                podcastEditorPresentation = PodcastEditorPresentation(subscription: subscription)
            },
            canDownloadEpisodes: { subscription in
                preparationPreviewViewModel.hasLoadedPreparedEpisodes
                    && allEpisodes(for: subscription).contains {
                        preparationPreviewViewModel.preparedEpisode(for: $0) == nil
                            && !preparationPreviewViewModel.isPreparing($0)
                    }
            },
            onDownloadEpisodes: { subscription in
                podcastEpisodeDownloadPresentation = PodcastEpisodeDownloadPresentation(
                    podcastTitle: subscription.title,
                    episodes: allEpisodes(for: subscription)
                )
            },
            onDelete: { subscription in
                requestPodcastDeletion(for: [subscription])
            },
            onDeleteSubscriptions: requestPodcastDeletion
        )
    }

    private var episodeDetailSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let selectedSubscription {
                let episodes = allEpisodes(for: selectedSubscription)
                HStack(alignment: .top, spacing: 12) {
                    PodcastArtworkView(
                        podcast: selectedSubscription,
                        artworkURL: artworkURL(for: selectedSubscription),
                        allowsInsecureHTTP: allowsInsecureArtwork(for: selectedSubscription),
                        size: 72,
                        cornerRadius: 16
                    )

                    VStack(alignment: .leading, spacing: 4) {
                        Text(selectedSubscription.title)
                            .font(.title2)
                            .fontWeight(.semibold)

                        podcastDescriptionSection(for: selectedSubscription)
                    }

                    Spacer()
                }

                if !podcastIssues(for: selectedSubscription).isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Podcast Issues")
                            .font(.headline)
                        ForEach(podcastIssues(for: selectedSubscription)) { failure in
                            Text(failure.message)
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                    }
                }

                if let podcastPreviewErrorMessage = podcastPreviewViewModel.lastErrorMessage {
                    Text(podcastPreviewErrorMessage)
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                if episodes.isEmpty,
                   unmatchedDeviceFiles(for: selectedSubscription).isEmpty {
                    if podcastPreviewViewModel.isLoading {
                        VStack(spacing: 10) {
                            ProgressView()
                                .controlSize(.large)
                            Text("Loading episodes…")
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ContentUnavailableView(
                            "No Episodes Yet",
                            systemImage: "waveform",
                            description: Text("Refresh podcasts to load the latest retained episodes.")
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                } else {
                    List {
                        ForEach(episodes) { episode in
                            episodeRow(for: episode)
                        }

                        olderDeviceFilesSection(for: selectedSubscription)
                    }
                    .listStyle(.plain)
                }
            } else {
                VStack(spacing: 16) {
                    ContentUnavailableView(
                        "Choose a Podcast",
                        systemImage: "music.note.list",
                        description: Text("Select a podcast to browse its current episodes, or add another podcast.")
                    )

                    Button("Add Podcast", systemImage: "plus") {
                        presentNewPodcastEditor()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        // Align the list bottom with the sidebar above its refresh-status footer.
        .padding(.bottom, PodcastLibraryLayout.footerReservedHeight)
        .padding(14)
    }

    private var podcastPlaylistDetailSection: some View {
        let playlist = podcastPlaylistViewModel.playlist(id: selectedPlaylistID)
        return PodcastPlaylistDetailView(
            playlist: playlist,
            entries: playlist.map {
                podcastPlaylistPresentationViewModel.presentation.entries(reflecting: $0)
            } ?? ResolvedPodcastPlaylistEntries(explicit: [], automatic: []),
            isOnDevice: isPlaylistEpisodeOnDevice,
            isDownloaded: { preparationPreviewViewModel.preparedEpisode(for: $0) != nil },
            playlists: podcastPlaylistViewModel.playlists,
            automaticPlaylistIDs: podcastPlaylistPresentationViewModel.presentation.automaticPlaylistIDs,
            onTogglePlaylist: { entry, playlist in
                do {
                    try podcastPlaylistViewModel.toggleMembership(
                        entry.episode,
                        in: playlist.id,
                        isAutomaticallyIncluded: podcastPlaylistPresentationViewModel.presentation
                            .automaticPlaylistIDs(containing: entry.episode).contains(playlist.id),
                        deviceFileURL: playlistDeviceFileURL(for: entry.episode)
                    )
                    rebuildSyncPlan()
                } catch {}
            },
            onAddPlaylist: presentNewPlaylistEditor,
            onMove: { sourceIndexes, destinationIndex in
                guard let selectedPlaylistID else { return }
                do {
                    try podcastPlaylistViewModel.moveEntries(
                        in: selectedPlaylistID,
                        from: sourceIndexes,
                        to: destinationIndex
                    )
                    rebuildSyncPlan()
                } catch {}
            },
            onRemoveExplicit: { entry in
                guard let selectedPlaylistID else { return }
                do {
                    try podcastPlaylistViewModel.remove(entry.id, from: selectedPlaylistID)
                    rebuildSyncPlan()
                } catch {}
            },
            onPinAutomatic: { entry in
                guard let selectedPlaylistID else { return }
                let deviceFileURL = playlistDeviceFileURL(for: entry.episode)
                do {
                    try podcastPlaylistViewModel.add(
                        entry.episode,
                        to: selectedPlaylistID,
                        deviceFileURL: deviceFileURL
                    )
                    rebuildSyncPlan()
                } catch {}
            },
            onExcludeAutomatic: { entry in
                guard let selectedPlaylistID else { return }
                do {
                    try podcastPlaylistViewModel.excludeAutomaticEpisode(
                        entry.episode,
                        from: selectedPlaylistID,
                        deviceFileURL: playlistDeviceFileURL(for: entry.episode)
                    )
                    rebuildSyncPlan()
                } catch {}
            }
        )
    }

    private func presentNewPodcastEditor() {
        podcastEditorPresentation = PodcastEditorPresentation(draft: PodcastDraft())
    }

    private func presentNewPlaylistEditor() {
        podcastPlaylistEditorPresentation = PodcastPlaylistEditorPresentation()
    }

    @ViewBuilder
    private var syncControlsRow: some View {
        HStack {
            if let lastResult = syncExecutionViewModel.lastResult {
                Text(SyncPresentation.resultSummary(lastResult))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button("Sync") {
                openSyncDialog()
            }
            .disabled(preparationPreviewViewModel.isPreparing || activePlaylistSyncDownload != nil)
        }
    }

    @ViewBuilder
    private var otherAudioSection: some View {
        if deviceViewModel.selectedDevice != nil, deviceLibraryViewModel.isRefreshingManagedInventory {
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text("Reading podcasts on device…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } else if deviceViewModel.selectedDevice != nil,
                  deviceLibraryViewModel.hasOtherAudioAvailable {
            HStack(spacing: 8) {
                if deviceLibraryViewModel.hasOtherAudio {
                    Label(
                        "\(deviceLibraryViewModel.otherAudioFiles.count.formatted()) other audio file\(deviceLibraryViewModel.otherAudioFiles.count == 1 ? "" : "s")",
                        systemImage: "waveform"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    Spacer()

                    Button("Review…") {
                        presentOtherAudioReview()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                } else {
                    Button {
                        presentOtherAudioReview()
                    } label: {
                        Label("Scan for Other Audio…", systemImage: "waveform.badge.magnifyingglass")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
    }

    @ViewBuilder
    private var otherAudioReviewSheet: some View {
        if let selectedDevice = deviceViewModel.selectedDevice {
            OtherAudioReviewView(
                deviceName: selectedDevice.name,
                podcastDirectoryPath: selectedDevice.podcastDirectoryURL.path,
                files: deviceLibraryViewModel.otherAudioFiles,
                selectedFiles: selectedOtherAudioDeletionTargets,
                isReviewing: deviceLibraryViewModel.isReviewingOtherAudio,
                inspectedFileCount: deviceLibraryViewModel.otherAudioReviewInspectedFileCount,
                reviewMessage: deviceLibraryViewModel.otherAudioReviewMessage,
                errorMessage: deviceLibraryViewModel.lastErrorMessage,
                relativePath: relativeDevicePodcastPath,
                onToggleSelection: toggleOtherAudioDeletionSelection,
                onReview: startOtherAudioReview,
                onCancelReview: deviceLibraryViewModel.cancelOtherAudioReview,
                onDeleteSelected: deleteSelectedOtherAudio,
                onClose: { isShowingOtherAudioReview = false }
            )
        }
    }

    @ViewBuilder
    private var syncDialog: some View {
        SyncDialogView(
            plan: syncPlanViewModel.plan,
            progress: syncExecutionViewModel.progress,
            isSyncing: syncExecutionViewModel.isSyncing,
            isPlanning: syncPlanViewModel.isPlanning,
            planningErrorTitle: syncPlanViewModel.planningErrorTitle,
            planningErrorMessage: syncPlanViewModel.lastErrorMessage,
            incompleteCopyRecoveryTarget: syncPlanViewModel.incompleteCopyRecoveryTarget,
            isReplacementPlanReady: syncPlanViewModel.isReplacementPlanReady,
            lastResult: syncExecutionViewModel.lastResult,
            lastErrorMessage: syncExecutionViewModel.lastErrorMessage,
            preparedEpisodeCount: preparationPreviewViewModel.preparedEpisodes.count,
            enabledSubscriptionCount: enabledSubscriptionCount,
            cleanupMaximumEpisodesPerPodcast: viewModel.settings.deviceCleanupPolicy.maximumEpisodesPerPodcast,
            isPresented: $isShowingSyncDialog,
            ejectAfterSync: $isEjectAfterSyncEnabled,
            deleteDownloadsAfterSync: $isDeleteDownloadedAfterSyncEnabled,
            onEjectAfterSyncChange: {
                saveSyncPreferences()
                rebuildSyncPlan()
            },
            onDeleteDownloadsAfterSyncChange: saveSyncPreferences,
            onToggleCleanupDeletion: toggleCleanupDeletionSelection,
            onTogglePlaylistProtectedDeletion: togglePlaylistProtectedDeletionSelection,
            onReplaceIncompleteCopy: selectIncompleteCopyForReplacement,
            onSync: { Task { await runSync() } },
            cleanupCandidates: cleanupReview.candidates,
            playlists: podcastPlaylistViewModel.playlists,
            playlistErrorMessage: cleanupReview.lastErrorMessage,
            cleanupEpisode: cleanupPlaylistEpisode,
            automaticPlaylistIDs: { podcastPlaylistPresentationViewModel.presentation.automaticPlaylistIDs(containing: $0) },
            onToggleCleanupPlaylist: toggleCleanupPlaylist
        )
    }

    @ViewBuilder
    private func episodeRow(for episode: Episode) -> some View {
        let status = episodeStatus(for: episode)
        let deviceFileURL = status.deviceFileURL
        let isSelectedForDeviceRemoval = deviceFileURL.map {
            manuallySelectedDeletionTargets.contains($0.standardizedFileURL)
        } ?? false

        EpisodeRowView(
            episode: episode,
            isNoLongerInCurrentFeed: podcastPreviewViewModel.isNoLongerInCurrentFeed(episode),
            isNew: episode.subscriptionID.map {
                podcastActivityViewModel.newEpisodeIDs(for: $0).contains(episode.id)
            } ?? false,
            isExpanded: isEpisodeExpanded(episode),
            durationLabel: episodeDurationLabel(for: episode),
            downloadLabel: status.preparedEpisode.map(downloadedEpisodeLabel(for:))
                ?? status.downloadedRecord.map(downloadedEpisodeLabel(for:)),
            downloadWarnings: status.preparedEpisode?.preparationWarnings ?? [],
            downloadErrorMessage: status.preparationFailure?.message,
            removedLabel: visibleRemovedLabel(for: status),
            isOnDevice: deviceFileURL != nil,
            isSelectedForDeviceRemoval: isSelectedForDeviceRemoval,
            isPrepared: status.preparedEpisode != nil,
            isPreparing: preparationPreviewViewModel.isPreparing(episode),
            playlists: podcastPlaylistViewModel.playlists,
            automaticPlaylistIDs: podcastPlaylistPresentationViewModel.presentation.automaticPlaylistIDs(
                containing: episode
            ),
            onToggleDetails: { toggleEpisodeDetails(for: episode) },
            onToggleDeviceRemoval: {
                if let deviceFileURL {
                    requestDeviceRemoval(for: episode, deviceFileURL: deviceFileURL)
                }
            },
            onRemoveDownload: {
                requestLocalDownloadDeletion(for: episode)
            },
            onCancelDownload: {
                preparationPreviewViewModel.cancelPreparation(for: episode)
            },
            onDownload: {
                downloadEpisodes([episode])
            },
            onTogglePlaylist: { playlist in
                togglePlaylistMembership(for: episode, playlist: playlist)
            },
            details: { episodeDetails(for: episode, status: status) }
        )
    }

    private func togglePlaylistMembership(for episode: Episode, playlist: PodcastPlaylist) {
        do {
            if playlist.contains(episode)
                || podcastPlaylistPresentationViewModel.presentation.automaticPlaylistIDs(containing: episode).contains(playlist.id) {
                try podcastPlaylistViewModel.removeMembership(
                    episode, from: playlist.id, deviceFileURL: playlistDeviceFileURL(for: episode)
                )
                rebuildSyncPlan()
                return
            }

            let isAvailable = preparationPreviewViewModel.preparedEpisode(for: episode) != nil
                || deviceLibraryViewModel.file(for: episode) != nil
            if isAvailable {
                try podcastPlaylistViewModel.add(
                    episode,
                    to: playlist.id,
                    deviceFileURL: deviceLibraryViewModel.file(for: episode)
                )
                rebuildSyncPlan()
            } else {
                pendingPlaylistDownload = PendingPlaylistDownload(
                    episode: episode,
                    playlistID: playlist.id,
                    playlistName: playlist.name
                )
            }
        } catch {}
    }

    private func downloadAndAddToPlaylist(_ request: PendingPlaylistDownload) {
        pendingPlaylistDownload = nil
        Task {
            await preparationPreviewViewModel.prepare([request.episode], settings: viewModel.settings)
            guard preparationPreviewViewModel.preparedEpisode(for: request.episode) != nil else {
                if preparationPreviewViewModel.requiresInsecureDownloadPermission(for: request.episode) {
                    pendingPlaylistAdditionAfterInsecureDownload = request
                    enqueueInsecureDownloadPermissions(for: [request.episode])
                }
                return
            }
            do {
                try podcastPlaylistViewModel.add(request.episode, to: request.playlistID)
            } catch {
                return
            }
            let downloadedEpisodes = successfullyDownloadedEpisodes(from: [request.episode])
            await automaticDownloadViewModel.markDownloaded(downloadedEpisodes)
            await podcastActivityViewModel.acknowledge(downloadedEpisodes)
            showDownloadSummary(downloadedEpisodes)
            rebuildSyncPlan()
        }
    }

    private func requestLocalDownloadDeletion(for episode: Episode) {
        let playlists = podcastPlaylistViewModel.playlists(containing: episode)
        if !playlists.isEmpty, deviceLibraryViewModel.file(for: episode) == nil {
            pendingPlaylistLocalDownloadDeletion = PendingPlaylistEpisodeAction(
                episode: episode,
                playlists: playlists,
                deviceFileURL: nil
            )
            return
        }
        deleteLocalDownload(episode)
    }

    private func deleteLocalDownload(_ episode: Episode) {
        Task {
            await preparationPreviewViewModel.removePreparedEpisode(for: episode)
            rebuildSyncPlan()
        }
    }

    private func deleteLocalDownloadAndPlaylistMembership(_ episode: Episode) {
        pendingPlaylistLocalDownloadDeletion = nil
        Task {
            await preparationPreviewViewModel.removePreparedEpisode(for: episode)
            guard preparationPreviewViewModel.preparedEpisode(for: episode) == nil else { return }
            do {
                try podcastPlaylistViewModel.removeFromAllPlaylists(episode)
            } catch {
                return
            }
            rebuildSyncPlan()
        }
    }

    private func requestDeviceRemoval(for episode: Episode, deviceFileURL: URL) {
        let standardizedURL = deviceFileURL.standardizedFileURL
        if manuallySelectedDeletionTargets.contains(standardizedURL) {
            toggleDeletionSelection(for: deviceFileURL)
            return
        }
        let playlists = podcastPlaylistViewModel.playlists(containing: episode)
        if playlists.isEmpty {
            toggleDeletionSelection(for: deviceFileURL)
        } else {
            pendingPlaylistDeviceRemoval = PendingPlaylistEpisodeAction(
                episode: episode,
                playlists: playlists,
                deviceFileURL: deviceFileURL
            )
        }
    }

    private func deletePodcastPlaylist(_ playlist: PodcastPlaylist) {
        pendingPodcastPlaylistDeletion = nil
        do {
            try podcastPlaylistViewModel.deletePlaylist(id: playlist.id)
            if selectedPlaylistID == playlist.id {
                selectedPlaylistID = podcastPlaylistViewModel.playlists.first?.id
            }
            rebuildSyncPlan()
        } catch {}
    }

    private func retryInsecureDownload(_ episode: Episode, alwaysAllow: Bool) {
        insecureDownloadEpisode = nil
        var downloadSettings = viewModel.settings
        downloadSettings.allowsInsecureDownloads = true
        var episodesToPrepare = [episode]

        if alwaysAllow {
            viewModel.replaceSettings(downloadSettings)
            episodesToPrepare.append(contentsOf: insecureDownloadQueue)
            insecureDownloadQueue.removeAll()
        } else {
            allowArtworkOnce(for: episode)
        }
        let requestedEpisodes = episodesToPrepare
        let requestedSettings = downloadSettings

        Task {
            await preparationPreviewViewModel.prepare(requestedEpisodes, settings: requestedSettings)
            if let pendingRequest = pendingPlaylistAdditionAfterInsecureDownload,
               requestedEpisodes.contains(where: { $0.id == pendingRequest.episode.id }),
               preparationPreviewViewModel.preparedEpisode(for: pendingRequest.episode) != nil {
                try? podcastPlaylistViewModel.add(pendingRequest.episode, to: pendingRequest.playlistID)
                pendingPlaylistAdditionAfterInsecureDownload = nil
            }
            let downloadedEpisodes = successfullyDownloadedEpisodes(from: requestedEpisodes)
            await automaticDownloadViewModel.markDownloaded(downloadedEpisodes)
            await podcastActivityViewModel.acknowledge(downloadedEpisodes)
            showDownloadSummary(downloadedEpisodes)
            rebuildSyncPlan()
            showNextInsecureDownloadPrompt()
            finishPlaylistSyncDownloadIfReady()
        }
    }

    private func downloadEpisodes(_ episodes: [Episode]) {
        // Recheck at confirmation: automatic downloads may have started while the sheet was open.
        let requestedEpisodes = episodes.filter {
            preparationPreviewViewModel.preparedEpisode(for: $0) == nil
                && !preparationPreviewViewModel.isPreparing($0)
        }
        guard !requestedEpisodes.isEmpty else { return }
        Task {
            await preparationPreviewViewModel.prepare(requestedEpisodes, settings: viewModel.settings)
            let downloadedEpisodes = successfullyDownloadedEpisodes(from: requestedEpisodes)
            await automaticDownloadViewModel.markDownloaded(downloadedEpisodes)
            await podcastActivityViewModel.acknowledge(downloadedEpisodes)
            showDownloadSummary(downloadedEpisodes)
            let permissionEpisodes = requestedEpisodes.filter {
                preparationPreviewViewModel.requiresInsecureDownloadPermission(for: $0)
            }
            enqueueInsecureDownloadPermissions(for: permissionEpisodes)
            rebuildSyncPlan()
        }
    }

    private func enqueueInsecureDownloadPermissions(for episodes: [Episode]) {
        var queuedIDs = Set(([insecureDownloadEpisode].compactMap { $0 } + insecureDownloadQueue).compactMap {
            AutomaticDownloadEpisodeID($0)
        })
        insecureDownloadQueue.append(contentsOf: episodes.filter { episode in
            guard let episodeID = AutomaticDownloadEpisodeID(episode) else { return false }
            return queuedIDs.insert(episodeID).inserted
        })
        showNextInsecureDownloadPrompt()
    }

    private func finishInsecureDownloadPrompt() {
        if let insecureDownloadEpisode,
           pendingPlaylistAdditionAfterInsecureDownload?.episode.id == insecureDownloadEpisode.id {
            pendingPlaylistAdditionAfterInsecureDownload = nil
        }
        insecureDownloadEpisode = nil
        showNextInsecureDownloadPrompt()
        finishPlaylistSyncDownloadIfReady()
    }

    private func showNextInsecureDownloadPrompt() {
        guard insecureDownloadEpisode == nil, !insecureDownloadQueue.isEmpty else { return }
        insecureDownloadEpisode = insecureDownloadQueue.removeFirst()
    }

    private func allowArtworkOnce(for episode: Episode) {
        if let artworkURL = episode.artworkURL {
            temporarilyAllowedInsecureArtworkURLs.insert(artworkURL)
        }

        guard let subscriptionID = episode.subscriptionID,
              let subscription = viewModel.podcastSubscriptions.first(where: { $0.id == subscriptionID }),
              let artworkURL = artworkURL(for: subscription) else {
            return
        }
        temporarilyAllowedInsecureArtworkURLs.insert(artworkURL)
    }

    private func allowsInsecureArtwork(for subscription: PodcastSubscription) -> Bool {
        guard let artworkURL = artworkURL(for: subscription) else { return false }
        return viewModel.settings.allowsInsecureDownloads
            || temporarilyAllowedInsecureArtworkURLs.contains(artworkURL)
    }

    @ViewBuilder
    private func episodeDetails(for episode: Episode, status: EpisodeStatus) -> some View {
        EpisodeDetailsView(
            episode: episode,
            durationLabel: episodeDurationLabel(for: episode),
            downloadLabel: status.preparedEpisode.map(downloadedEpisodeLabel(for:))
                ?? status.downloadedRecord.map(downloadedEpisodeLabel(for:)),
            downloadWarnings: status.preparedEpisode?.preparationWarnings ?? [],
            removedLabel: visibleRemovedLabel(for: status)
        )
    }

    private func visibleRemovedLabel(for status: EpisodeStatus) -> String? {
        guard status.deviceFileURL == nil else {
            return nil
        }
        return status.removedRecord.map(removedEpisodeLabel(for:))
    }

    private func episodeStatus(for episode: Episode) -> EpisodeStatus {
        EpisodeStatus(
            preparedEpisode: preparationPreviewViewModel.preparedEpisode(for: episode),
            downloadedRecord: preparationPreviewViewModel.downloadedRecord(for: episode),
            removedRecord: removedEpisodeHistoryViewModel.removedRecord(for: episode),
            preparationFailure: preparationPreviewViewModel.failure(for: episode),
            deviceFileURL: deviceLibraryViewModel.file(for: episode)
        )
    }

    @ViewBuilder
    private func olderDeviceFilesSection(for subscription: PodcastSubscription) -> some View {
        let unmatchedFiles = unmatchedDeviceFiles(for: subscription)

        if deviceViewModel.selectedDevice != nil, !unmatchedFiles.isEmpty {
            DisclosureGroup {
                ForEach(unmatchedFiles, id: \.path) { fileURL in
                    let standardizedFileURL = fileURL.standardizedFileURL
                    let isSelectedForRemoval = manuallySelectedDeletionTargets.contains(standardizedFileURL)

                    HStack(spacing: 8) {
                        Text(EpisodeFileName.parsedMetadata(from: fileURL)?.episodeTitle ?? fileURL.lastPathComponent)
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        Spacer()

                        DevicePresenceToggle(
                            isSelectedForRemoval: isSelectedForRemoval,
                            onToggleSelection: {
                                toggleDeletionSelection(for: fileURL)
                            }
                        )
                    }
                    .padding(.vertical, 3)
                }
            } label: {
                Text("Older episodes on MP3 player (\(unmatchedFiles.count))")
                    .font(.caption)
                    .fontWeight(.medium)
                    .foregroundStyle(.secondary)
            }
            .listRowSeparator(.hidden)
        }
    }

    private func unmatchedDeviceFiles(for subscription: PodcastSubscription) -> [URL] {
        deviceLibraryViewModel.unmatchedFiles(
            for: subscription,
            episodes: allEpisodes(for: subscription)
        )
    }

    private var selectedSubscription: PodcastSubscription? {
        guard let selectedPodcastID else { return nil }
        return viewModel.podcastSubscriptions.first(where: { $0.id == selectedPodcastID })
    }

    private var deviceSelectionBinding: Binding<String> {
        Binding(
            get: { deviceViewModel.selectedDevice?.id ?? "" },
            set: { newValue in
                guard !newValue.isEmpty else { return }
                deviceViewModel.selectDevice(id: newValue)
                Task { await refreshDeviceLibrary() }
            }
        )
    }

    @MainActor
    private func savePodcast(_ updatedDraft: PodcastDraft) async throws {
        if updatedDraft.id == nil {
            let subscriptionID = try await viewModel.addPodcast(from: updatedDraft)
            refreshAddedSubscriptions(withIDs: [subscriptionID])
            return
        }

        let previousSubscription = updatedDraft.id.flatMap { subscriptionID in
            viewModel.podcastSubscriptions.first(where: { $0.id == subscriptionID })
        }
        try await viewModel.updatePodcast(from: updatedDraft)
        await automaticDownloadViewModel.applyPreferences(
            subscriptions: viewModel.podcastSubscriptions,
            limit: viewModel.settings.automaticDownloadLimit
        )
        await podcastPreviewViewModel.loadCachedPreview(for: viewModel.podcastSubscriptions)
        if let subscription = viewModel.podcastSubscriptions.first(where: { $0.id == updatedDraft.id }),
           previousSubscription?.rssURL != subscription.rssURL {
            _ = await podcastActivityViewModel.updateAfterRefresh(
                subscriptions: viewModel.podcastSubscriptions,
                episodes: podcastPreviewViewModel.allEpisodes,
                refreshedSubscriptionIDs: [subscription.id],
                failedSubscriptionIDs: []
            )
        }
        if let subscription = viewModel.podcastSubscriptions.first(where: { $0.id == updatedDraft.id }),
           shouldActivateAutomaticDownloads(
               previousSubscription: previousSubscription,
               updatedSubscription: subscription,
               limit: viewModel.settings.automaticDownloadLimit
           ) {
            Task {
                await activateAutomaticDownloads(
                    for: [subscription.id],
                    limit: viewModel.settings.automaticDownloadLimit
                )
            }
        }
        await refreshDeviceLibrary()
    }

    private func shouldActivateAutomaticDownloads(
        previousSubscription: PodcastSubscription?,
        updatedSubscription: PodcastSubscription,
        limit: AutomaticDownloadLimit
    ) -> Bool {
        guard limit != .off,
              updatedSubscription.isEnabled,
              updatedSubscription.includesInAutomaticDownloads,
              let previousSubscription else { return false }
        return !previousSubscription.isEnabled
            || !previousSubscription.includesInAutomaticDownloads
    }

    private func activateAutomaticDownloads(
        for subscriptionIDs: Set<UUID>,
        additionalNewEpisodeIDsBySubscription: [UUID: Set<String>] = [:],
        limit: AutomaticDownloadLimit
    ) async {
        let newEpisodeIDsBySubscription = Dictionary(uniqueKeysWithValues: subscriptionIDs.map {
            subscriptionID in
            let newEpisodeIDs = podcastActivityViewModel.newEpisodeIDs(for: subscriptionID)
            let additionalEpisodeIDs = additionalNewEpisodeIDsBySubscription[subscriptionID] ?? []
            return (subscriptionID, newEpisodeIDs.union(additionalEpisodeIDs))
        })
        let episodesToDownload = await automaticDownloadViewModel.activateDownloadsForCurrentlyNewEpisodes(
            subscriptionIDs: subscriptionIDs,
            subscriptions: viewModel.podcastSubscriptions,
            episodes: podcastPreviewViewModel.allEpisodes,
            newEpisodeIDsBySubscription: newEpisodeIDsBySubscription,
            downloadedEpisodeIDs: preparationPreviewViewModel.downloadedEpisodeIDs,
            limit: limit
        )
        guard !episodesToDownload.isEmpty else { return }

        activeAutomaticDownloadOperations += 1
        defer { activeAutomaticDownloadOperations -= 1 }
        await preparationPreviewViewModel.prepare(episodesToDownload, settings: viewModel.settings)
        let downloadedEpisodes = successfullyDownloadedEpisodes(from: episodesToDownload)
        await automaticDownloadViewModel.markDownloaded(downloadedEpisodes)
        await podcastActivityViewModel.acknowledge(downloadedEpisodes)
        showDownloadSummary(downloadedEpisodes)
        enqueueInsecureDownloadPermissions(for: episodesToDownload.filter {
            preparationPreviewViewModel.requiresInsecureDownloadPermission(for: $0)
        })
        rebuildSyncPlan()
    }

    private func successfullyDownloadedEpisodes(from episodes: [Episode]) -> [Episode] {
        episodes.filter { preparationPreviewViewModel.preparedEpisode(for: $0) != nil }
    }

    private func showDownloadSummary(_ downloadedEpisodes: [Episode]) {
        guard !downloadedEpisodes.isEmpty else { return }
        try? podcastPlaylistViewModel.recordDownloadedEpisodes(downloadedEpisodes)
        let newDownloads = downloadedEpisodes.map(PodcastRefreshEpisodeDetail.init)
        downloadedEpisodesForCurrentSummary = PodcastRefreshEpisodeDetail.merging(
            downloadedEpisodesForCurrentSummary,
            with: newDownloads
        )

        switch podcastRefreshStatus {
        case .refreshing, .checked:
            return
        case .completed(var summary):
            summary.scope = combinedDownloadSummaryScope(
                existingScope: summary.scope,
                downloadedEpisodes: downloadedEpisodesForCurrentSummary
            )
            summary.recordDownloadedEpisodes(newDownloads)
            summary.downloadedEpisodes = downloadedEpisodesForCurrentSummary
            podcastRefreshStatus = .completed(summary)
        case nil:
            podcastRefreshStatus = .completed(PodcastRefreshSummary(
                scope: combinedDownloadSummaryScope(
                    existingScope: nil,
                    downloadedEpisodes: downloadedEpisodesForCurrentSummary
                ),
                checkedPodcastCount: nil,
                discoveredEpisodeCount: nil,
                downloadedEpisodes: downloadedEpisodesForCurrentSummary,
                remainingNewEpisodes: [],
                issues: []
            ))
        }
    }

    private func combinedDownloadSummaryScope(
        existingScope: PodcastRefreshDisplayScope?,
        downloadedEpisodes: [PodcastRefreshEpisodeDetail]
    ) -> PodcastRefreshDisplayScope {
        if existingScope == .allPodcasts { return .allPodcasts }

        var podcastTitles = Set(downloadedEpisodes.map(\.podcastTitle))
        if case let .podcast(existingTitle)? = existingScope {
            podcastTitles.insert(existingTitle)
        }
        if podcastTitles.count == 1, let podcastTitle = podcastTitles.first {
            return .podcast(podcastTitle)
        }
        return .allPodcasts
    }

    private func refreshPodcastPreview() async {
        let refreshedSubscriptions = viewModel.podcastSubscriptions.filter(\.isEnabled)
        await coordinatePodcastRefresh(.allEnabledPodcasts(refreshedSubscriptions))
    }

    private func loadCachedPodcastPreviewForStartup() async {
        guard viewModel.hasPodcasts, !podcastPreviewViewModel.hasPreviewData else { return }
        await podcastPreviewViewModel.loadCachedPreview(for: viewModel.podcastSubscriptions)
        startupPerformanceTracker.mark("cached episodes visible")
    }

    private func loadPersistedEpisodeStateForStartup() async {
        guard !preparationPreviewViewModel.hasLoadedPreparedEpisodes
            || !automaticDownloadViewModel.hasLoadedState
            || !podcastActivityViewModel.hasLoadedState
            || !removedEpisodeHistoryViewModel.hasLoadedRemovedEpisodes
        else { return }

        do {
            try await appDataWorkflow.loadEpisodeState()
            episodeStateLoadError = nil
            startupPerformanceTracker.mark("persisted episode state ready")
        } catch {
            episodeStateLoadError = error.localizedDescription
            appDataMessage = "Could not load episode history: \(error.localizedDescription). Restart the app to retry."
        }
    }

    // Resolve these dependencies after SwiftUI has restored the retained State models.
    // Capturing init's temporary models can refresh the cache without updating the screen.
    private var podcastRefreshCoordinator: PodcastRefreshCoordinator {
        PodcastRefreshCoordinator(
            podcastPreview: podcastPreviewViewModel,
            podcastLibrary: viewModel,
            podcastActivity: podcastActivityViewModel,
            automaticDownloads: automaticDownloadViewModel,
            episodePreparation: preparationPreviewViewModel
        )
    }

    private var appDataWorkflow: AppDataWorkflow {
        AppDataWorkflow(
            library: viewModel,
            preparation: preparationPreviewViewModel,
            automaticDownloads: automaticDownloadViewModel,
            activity: podcastActivityViewModel,
            removalHistory: removedEpisodeHistoryViewModel,
            episodeStore: startupEpisodeStateStore
        )
    }

    private var hasLoadedEpisodeState: Bool {
        episodeStateLoadError == nil
            && preparationPreviewViewModel.hasLoadedPreparedEpisodes
            && automaticDownloadViewModel.hasLoadedState
            && podcastActivityViewModel.hasLoadedState
            && removedEpisodeHistoryViewModel.hasLoadedRemovedEpisodes
    }

    private func loadDevicesForStartup() async {
        guard !deviceViewModel.hasLoadedDevices else { return }
        await deviceViewModel.refresh()
        startupPerformanceTracker.mark("devices discovered")
    }

    private func refreshPodcastsForStartup() async {
        guard viewModel.hasPodcasts else { return }
        await refreshPodcastPreview()
        startupPerformanceTracker.mark("network podcasts refreshed")
    }

    private func refreshPodcastPreview(for subscription: PodcastSubscription) async {
        await coordinatePodcastRefresh(.podcast(subscription))
    }

    private func refreshPodcastPreview(forNewSubscriptions subscriptions: [PodcastSubscription]) async {
        await coordinatePodcastRefresh(.newPodcasts(subscriptions))
    }

    private func coordinatePodcastRefresh(_ scope: PodcastRefreshScope) async {
        guard hasLoadedEpisodeState else { return }
        let displayScope = podcastRefreshDisplayScope(for: scope)
        downloadedEpisodesForCurrentSummary = []
        podcastRefreshStatus = .refreshing(displayScope)
        let outcome = await podcastRefreshCoordinator.refresh(scope) { checkedPodcastCount, discoveredEpisodeCount in
            podcastRefreshStatus = .checked(
                displayScope,
                checkedPodcastCount: checkedPodcastCount,
                discoveredEpisodeCount: discoveredEpisodeCount
            )
        }
        preparationPreviewViewModel.rememberEpisodeTitles(podcastPreviewViewModel.allEpisodes)
        downloadedEpisodesForCurrentSummary = PodcastRefreshEpisodeDetail.merging(
            downloadedEpisodesForCurrentSummary,
            with: outcome.downloadedEpisodes.map(PodcastRefreshEpisodeDetail.init)
        )
        try? podcastPlaylistViewModel.recordDownloadedEpisodes(outcome.downloadedEpisodes)
        podcastRefreshStatus = .completed(refreshSummary(
            for: scope,
            displayScope: displayScope,
            outcome: outcome
        ))
        enqueueInsecureDownloadPermissions(for: outcome.episodesRequiringInsecureDownloadPermission)
        if outcome.attemptedAutomaticDownloads {
            rebuildSyncPlan()
        }
    }

    private func refreshSummary(
        for scope: PodcastRefreshScope,
        displayScope: PodcastRefreshDisplayScope,
        outcome: PodcastRefreshOutcome
    ) -> PodcastRefreshSummary {
        let scopedPodcastIDs = Set(scope.podcasts.map(\.id))
        let remainingNewEpisodes = podcastPreviewViewModel.allEpisodes.filter { episode in
            guard let podcastID = episode.subscriptionID,
                  scopedPodcastIDs.contains(podcastID) else { return false }
            return podcastActivityViewModel.newEpisodeIDs(for: podcastID).contains(episode.id)
        }

        let refreshIssues = outcome.refreshFailures.enumerated().map { index, failure in
            PodcastRefreshIssue(
                id: "refresh|\(failure.subscriptionID.uuidString)|\(index)",
                title: "Podcast refresh failed",
                podcastTitle: failure.subscriptionTitle,
                message: failure.message
            )
        }
        let automaticDownloadIssues = outcome.automaticDownloadFailures.map { episode in
            PodcastRefreshIssue(
                id: "download|\(episode.subscriptionID?.uuidString ?? episode.sourceFeedURL.absoluteString)|\(episode.id)",
                title: episode.title,
                podcastTitle: episode.podcastTitle,
                message: preparationPreviewViewModel.failure(for: episode)?.message
                    ?? "The automatic download did not finish."
            )
        }

        return PodcastRefreshSummary(
            scope: displayScope,
            checkedPodcastCount: outcome.checkedPodcastCount,
            discoveredEpisodeCount: outcome.discoveredEpisodeCount,
            downloadedEpisodes: downloadedEpisodesForCurrentSummary,
            remainingNewEpisodes: remainingNewEpisodes.map(PodcastRefreshEpisodeDetail.init),
            issues: refreshIssues + automaticDownloadIssues
        )
    }

    private func podcastRefreshDisplayScope(for scope: PodcastRefreshScope) -> PodcastRefreshDisplayScope {
        switch scope {
        case .allEnabledPodcasts:
            return .allPodcasts
        case let .podcast(subscription):
            return .podcast(subscription.title)
        case let .newPodcasts(subscriptions):
            if subscriptions.count == 1, let subscription = subscriptions.first {
                return .podcast(subscription.title)
            }
            return .allPodcasts
        }
    }

    private func refreshAllContent() async {
        await refreshPodcastPreview()
        await refreshDeviceLibrary()
    }

    private func refreshContent(for subscription: PodcastSubscription) async {
        await refreshPodcastPreview(for: subscription)
        await refreshDeviceLibrary()
    }

    private func refreshAddedSubscriptions(withIDs subscriptionIDs: [PodcastSubscription.ID]) {
        guard !subscriptionIDs.isEmpty else { return }
        let addedIDSet = Set(subscriptionIDs)
        let addedSubscriptions = viewModel.podcastSubscriptions.filter { addedIDSet.contains($0.id) }
        guard !addedSubscriptions.isEmpty else { return }

        selectedPodcastID = subscriptionIDs[0]
        Task {
            await refreshPodcastPreview(forNewSubscriptions: addedSubscriptions)
            await refreshDeviceLibrary()
        }
    }

    private func rebuildSyncPlan() {
        syncPlanViewModel.prepareForPlanRebuild()
        refreshPodcastPlaylistPresentation()
        if let selectedDevice = deviceViewModel.selectedDevice,
           deviceLibraryViewModel.managedInventory?.canBeUsed(
               on: selectedDevice,
               subscriptions: viewModel.podcastSubscriptions
           ) != true {
            syncPlanViewModel.cancelPlanning()
            return
        }
        Task {
            await syncPlanViewModel.buildPlan(
                device: deviceViewModel.selectedDevice,
                preparedEpisodes: preparationPreviewViewModel.preparedEpisodes,
                subscriptions: viewModel.podcastSubscriptions,
                manualDeleteTargets: manuallySelectedDeletionTargets,
                replacementTargets: replacementTargets,
                cleanupPolicy: viewModel.settings.deviceCleanupPolicy,
                excludedCleanupTargets: excludedCleanupDeletionTargets,
                selectedPlaylistProtectedDeletionTargets: selectedPlaylistProtectedDeletionTargets,
                managedInventory: deviceLibraryViewModel.managedInventory,
                podcastPlaylistLibrary: podcastPlaylistViewModel.library,
                ejectAfterSync: isEjectAfterSyncEnabled
            )
            if isShowingSyncDialog, let plan = syncPlanViewModel.plan {
                cleanupReview.update(plan: plan)
            }
            refreshPodcastPlaylistPresentation()
        }
    }

    private func refreshPodcastPlaylistPresentation() {
        let shouldRememberResolvedEpisodes = deviceLibraryViewModel.managedInventory != nil
        podcastPlaylistPresentationViewModel.refresh(
            playlists: podcastPlaylistViewModel.playlists,
            subscriptions: viewModel.podcastSubscriptions,
            episodes: podcastPreviewViewModel.allEpisodes,
            preparedEpisodes: preparationPreviewViewModel.preparedEpisodes,
            recentlyDownloadedEntries: podcastPlaylistViewModel.library.recentlyDownloadedEntries,
            managedInventory: deviceLibraryViewModel.managedInventory,
            plannedRemovalURLs: Set(
                syncPlanViewModel.plan?.removalTargetURLs.map(\.standardizedFileURL) ?? []
            ),
            replacementTargets: replacementTargets,
            onResolvedAutomaticEpisodes: { episodes in
                guard shouldRememberResolvedEpisodes else { return }
                try? podcastPlaylistViewModel.seedRecentlyDownloadedEpisodes(episodes)
            }
        )
    }

    private func refreshDeviceLibrary() async {
        await deviceLibraryViewModel.refresh(
            device: deviceViewModel.selectedDevice,
            subscriptions: viewModel.podcastSubscriptions,
            episodes: viewModel.podcastSubscriptions.flatMap { allEpisodes(for: $0) },
            downloads: preparationPreviewViewModel.downloadedEpisodes
        )
        pruneManualDeletionTargets()
        pruneOtherAudioDeletionTargets()
        rebuildSyncPlan()
    }

    private func handleDeviceTopologyChange() {
        deviceTopologyRefreshTask?.cancel()
        deviceTopologyRefreshTask = Task {
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            await deviceViewModel.refresh()
            guard !Task.isCancelled else { return }
            await refreshDeviceLibrary()
        }
    }

    private func exportAppData() {
        let panel = NSSavePanel()
        panel.title = "Back Up App Data"
        panel.nameFieldStringValue = AppDataBackupService.defaultBackupFileName()
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false

        guard panel.runModal() == .OK, let destinationURL = panel.url else { return }

        Task {
            do {
                let backupURL = try await Task.detached {
                    try AppDataBackupService().exportBackup(to: destinationURL)
                }.value
                appDataMessage = "Exported app data to \(backupURL.lastPathComponent)."
            } catch {
                appDataMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    private func exportOPMLSubscriptions() {
        let panel = NSSavePanel()
        panel.title = "Export Podcasts"
        panel.nameFieldStringValue = "Simple Podcast Manager Podcasts"
        panel.allowedContentTypes = [opmlContentType]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false

        guard panel.runModal() == .OK, let destinationURL = panel.url else { return }

        do {
            let data = OPMLSubscriptionService().exportSubscriptions(viewModel.podcastSubscriptions)
            try data.write(to: destinationURL, options: .atomic)
            appDataMessage = "Exported podcasts to \(destinationURL.lastPathComponent)."
        } catch {
            appDataMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private var opmlContentType: UTType {
        UTType(filenameExtension: "opml") ?? .xml
    }

    private func openOPMLSubscriptionImport() {
        guard let window = NSApplication.shared.keyWindow ?? NSApplication.shared.mainWindow else {
            appDataMessage = "Could not open the OPML file picker."
            return
        }

        let panel = NSOpenPanel()
        panel.title = "Import Podcasts"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false

        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let sourceURL = panel.url else { return }
            handleOPMLFile(at: sourceURL)
        }
    }

    private func handleOPMLFile(at sourceURL: URL) {
        do {
            let canAccessURL = sourceURL.startAccessingSecurityScopedResource()
            defer {
                if canAccessURL {
                    sourceURL.stopAccessingSecurityScopedResource()
                }
            }

            let data = try Data(contentsOf: sourceURL)
            let preview = try OPMLSubscriptionService().importPreview(
                data: data,
                existingSubscriptions: viewModel.podcastSubscriptions
            )
            opmlImportPreview = preview
        } catch {
            appDataMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func importOPMLSubscriptions(_ preview: OPMLSubscriptionImportPreview) throws {
        let addedSubscriptionIDs = try viewModel.importSubscriptions(preview.subscriptionsToAdd)
        opmlImportPreview = nil
        appDataMessage = "Added \(preview.subscriptionsToAdd.count) podcast\(preview.subscriptionsToAdd.count == 1 ? "" : "s")."
        refreshAddedSubscriptions(withIDs: addedSubscriptionIDs)
    }

    private var canRestoreAppData: Bool {
        !isRestoringAppData
            && (hasLoadedEpisodeState || episodeStateLoadError != nil)
            && !syncExecutionViewModel.isSyncing
            && !preparationPreviewViewModel.isPreparing
            && !podcastPreviewViewModel.isLoading
            && activeAutomaticDownloadOperations == 0
            && podcastRefreshStatus?.isActive != true
    }

    private func importAppData() {
        guard canRestoreAppData else {
            appDataMessage = "Wait for refreshes, downloads, and sync to finish before restoring app data."
            return
        }
        let panel = NSOpenPanel()
        panel.title = "Restore App Data"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false

        guard panel.runModal() == .OK, let backupURL = panel.url else { return }
        guard confirmsAppDataRestore(from: backupURL) else { return }
        isRestoringAppData = true
        appDataMessage = nil

        Task {
            defer { isRestoringAppData = false }
            do {
                let previousBackupURL = try await appDataWorkflow.restore(from: backupURL)
                episodeStateLoadError = nil
                settingsRestoreRevision += 1
                await refreshRestoredAppData()
                appDataMessage = nil
                showAppDataRestoreSuccess(previousBackupURL: previousBackupURL)
            } catch {
                if error is AppDataReloadError { episodeStateLoadError = error.localizedDescription }
                appDataMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    private func confirmsAppDataRestore(from backupURL: URL) -> Bool {
        let confirmation = AppDataRestoreConfirmation(backupURL: backupURL)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = confirmation.title
        alert.informativeText = confirmation.message
        alert.addButton(withTitle: confirmation.cancelButtonTitle)
        let restoreButton = alert.addButton(withTitle: confirmation.restoreButtonTitle)
        restoreButton.hasDestructiveAction = true
        return alert.runModal() == .alertSecondButtonReturn
    }

    private func showAppDataRestoreSuccess(previousBackupURL: URL?) {
        let success = AppDataRestoreSuccess(previousBackupURL: previousBackupURL)
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = success.title
        alert.informativeText = success.message
        alert.addButton(withTitle: success.doneButtonTitle)

        if let previousBackupURL = success.previousBackupURL {
            alert.addButton(withTitle: success.showBackupButtonTitle)
            if alert.runModal() == .alertSecondButtonReturn {
                NSWorkspace.shared.activateFileViewerSelecting([previousBackupURL])
            }
        } else {
            alert.runModal()
        }
    }

    private func refreshRestoredAppData() async {
        loadSyncPreferences()
        appearancePreference?.wrappedValue = viewModel.settings.appearancePreference
        replacementTargets = []
        excludedCleanupDeletionTargets = []
        syncExecutionViewModel.clearLastResult()
        await podcastPlaylistViewModel.load()
        selectedPodcastID = PodcastSelectionPolicy.initialSelection
        selectedPlaylistID = podcastPlaylistViewModel.playlists.first?.id
        manuallySelectedDeletionTargets = []
        selectedOtherAudioDeletionTargets = []
        expandedEpisodeIDs = []
        expandedDescriptionPodcastIDs = []
        await refreshAllContent()
    }

    private func requestPodcastDeletion(for subscriptions: [PodcastSubscription]) {
        guard !subscriptions.isEmpty else { return }
        let subscriptionIDs = Set(subscriptions.map(\.id))
        let localDownloadCount = preparationPreviewViewModel.preparedEpisodes.count { preparedEpisode in
            preparedEpisode.episode.subscriptionID.map(subscriptionIDs.contains) == true
        }
        let playlistEntryCount = podcastPlaylistViewModel.playlists.reduce(into: 0) { count, playlist in
            count += playlist.entries.count { subscriptionIDs.contains($0.id.subscriptionID) }
        }
        let automaticPlaylistCount = podcastPlaylistViewModel.playlists.count { playlist in
            guard case .selectedPodcasts(let includedPodcastIDs) = playlist.automaticRule?.source else {
                return false
            }
            return !includedPodcastIDs.isDisjoint(with: subscriptionIDs)
        }

        pendingPodcastDeletionConfirmation = PodcastDeletionConfirmation(
            subscriptions: subscriptions,
            localDownloadCount: localDownloadCount,
            playlistEntryCount: playlistEntryCount,
            automaticPlaylistCount: automaticPlaylistCount
        )
    }

    private func confirmPodcastDeletion(_ confirmation: PodcastDeletionConfirmation) {
        pendingPodcastDeletionConfirmation = nil
        Task { await deletePodcasts(withIDs: Set(confirmation.subscriptionIDs)) }
    }

    private func deletePodcasts(withIDs subscriptionIDs: Set<PodcastSubscription.ID>) async {
        guard await preparationPreviewViewModel.removeDownloads(
            forSubscriptionIDs: subscriptionIDs
        ) else { return }
        do {
            try podcastPlaylistViewModel.removeEntries(forSubscriptionIDs: subscriptionIDs)
        } catch {
            return
        }

        let offsets = IndexSet(
            viewModel.podcastSubscriptions.indices.filter { index in
                subscriptionIDs.contains(viewModel.podcastSubscriptions[index].id)
            }
        )
        guard !offsets.isEmpty else { return }
        viewModel.removePodcasts(at: offsets)
        podcastPreviewViewModel.removePodcasts(withIDs: subscriptionIDs)
        selectedPodcastID = PodcastSelectionPolicy.selectionAfterRemovingPodcasts(
            currentSelection: selectedPodcastID,
            remainingSubscriptions: viewModel.podcastSubscriptions
        )
        _ = await podcastActivityViewModel.updateAfterRefresh(
            subscriptions: viewModel.podcastSubscriptions,
            episodes: podcastPreviewViewModel.allEpisodes,
            refreshedSubscriptionIDs: [],
            failedSubscriptionIDs: []
        )
        await automaticDownloadViewModel.applyPreferences(
            subscriptions: viewModel.podcastSubscriptions,
            limit: viewModel.settings.automaticDownloadLimit
        )
        await deviceLibraryViewModel.updateAfterRemovingPodcasts(
            device: deviceViewModel.selectedDevice,
            subscriptions: viewModel.podcastSubscriptions,
            episodes: viewModel.podcastSubscriptions.flatMap { allEpisodes(for: $0) },
            downloads: preparationPreviewViewModel.downloadedEpisodes
        )
        pruneManualDeletionTargets()
        pruneOtherAudioDeletionTargets()
        rebuildSyncPlan()
    }

    private func allEpisodes(for subscription: PodcastSubscription) -> [Episode] {
        podcastPreviewViewModel.episodesIncludingDownloads(
            for: subscription.id,
            preparedEpisodes: preparationPreviewViewModel.preparedEpisodes
        )
    }

    private func isEpisodeExpanded(_ episode: Episode) -> Bool {
        expandedEpisodeIDs.contains(episodeExpansionID(for: episode))
    }

    private func toggleEpisodeDetails(for episode: Episode) {
        let expansionID = episodeExpansionID(for: episode)
        if expandedEpisodeIDs.contains(expansionID) {
            expandedEpisodeIDs.remove(expansionID)
        } else {
            expandedEpisodeIDs.insert(expansionID)
        }
    }

    private func episodeExpansionID(for episode: Episode) -> String {
        let subscriptionID = episode.subscriptionID?.uuidString ?? episode.sourceFeedURL.absoluteString
        return "\(subscriptionID)::\(episode.id)"
    }

    @ViewBuilder
    private func podcastDescriptionSection(for subscription: PodcastSubscription) -> some View {
        if let description = podcastDescription(for: subscription) {
            let isExpanded = isPodcastDescriptionExpanded(for: subscription)
            let displayedDescription = isExpanded ? description : collapsedPodcastDescription(description)

            VStack(alignment: .leading, spacing: 6) {
                Text(displayedDescription)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)

                if displayedDescription != description || isExpanded {
                    Button {
                        togglePodcastDescriptionExpansion(for: subscription)
                    } label: {
                        Label(
                            isExpanded ? "Show less" : "Show more",
                            systemImage: isExpanded ? "chevron.up.circle" : "chevron.down.circle"
                        )
                    }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            .padding(.top, 4)
        }
    }

    private func podcastDescription(for subscription: PodcastSubscription) -> String? {
        [subscription.description, podcastPreviewViewModel.description(for: subscription.id)]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
    }

    private func isPlaylistEpisodeOnDevice(_ episode: Episode) -> Bool {
        deviceLibraryViewModel.file(for: episode) != nil
    }

    private func playlistDeviceFileURL(for episode: Episode) -> URL? {
        return deviceLibraryViewModel.file(for: episode)
    }

    private func isPodcastDescriptionExpanded(for subscription: PodcastSubscription) -> Bool {
        expandedDescriptionPodcastIDs.contains(subscription.id)
    }

    private func collapsedPodcastDescription(_ description: String) -> String {
        let maxCollapsedLength = 360
        guard description.count > maxCollapsedLength else {
            return description
        }

        let cutoffIndex = description.index(description.startIndex, offsetBy: maxCollapsedLength)
        let prefix = description[..<cutoffIndex]
        let wordBoundary = prefix.lastIndex(where: { $0 == " " || $0 == "\n" }) ?? cutoffIndex
        let trimmedPrefix = description[..<wordBoundary].trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(trimmedPrefix)..."
    }

    private func togglePodcastDescriptionExpansion(for subscription: PodcastSubscription) {
        if expandedDescriptionPodcastIDs.contains(subscription.id) {
            expandedDescriptionPodcastIDs.remove(subscription.id)
        } else {
            expandedDescriptionPodcastIDs.insert(subscription.id)
        }
    }

    private func podcastIssues(for subscription: PodcastSubscription) -> [FeedFetchFailure] {
        podcastPreviewViewModel.failures(for: subscription.id)
    }

    private func artworkURL(for subscription: PodcastSubscription) -> URL? {
        podcastPreviewViewModel.artworkURL(for: subscription.id) ?? subscription.artworkURL
    }

    private var enabledSubscriptionCount: Int {
        viewModel.podcastSubscriptions.filter(\.isEnabled).count
    }

    private var applicationErrorMessage: String? {
        viewModel.lastErrorMessage
            ?? preparationPreviewViewModel.lastErrorMessage
            ?? automaticDownloadViewModel.lastErrorMessage
            ?? podcastActivityViewModel.lastErrorMessage
            ?? podcastPlaylistViewModel.lastErrorMessage
            ?? removedEpisodeHistoryViewModel.lastErrorMessage
    }

    private func runSync() async {
        guard hasLoadedEpisodeState, !isRestoringAppData else { return }
        let syncingDeviceID = deviceViewModel.selectedDevice?.id
        let playlistEpisodeIDsByDeviceURL = podcastPlaylistViewModel.episodeIDsByDeviceURL {
            deviceLibraryViewModel.file(for: $0)
        }
        let playlistProtectedCandidates = syncPlanViewModel.plan?
            .playlistProtectedCleanupCandidates ?? []
        let workflow = SyncWorkflow(
            execution: syncExecutionViewModel,
            preparation: preparationPreviewViewModel,
            activity: podcastActivityViewModel,
            removalHistory: removedEpisodeHistoryViewModel,
            deviceLibrary: deviceLibraryViewModel
        )
        let succeeded = await workflow.run(
            plan: syncPlanViewModel.plan,
            subscriptions: viewModel.podcastSubscriptions,
            episodes: podcastPreviewViewModel.allEpisodes,
            deleteDownloadsAfterSync: isDeleteDownloadedAfterSyncEnabled
        )

        if isEjectAfterSyncEnabled {
            await deviceViewModel.refresh()
        }
        await refreshDeviceLibrary()
        if let result = syncExecutionViewModel.lastResult {
            let deletedTargetURLs = Set(result.deletedTargetURLs.map(\.standardizedFileURL))
            let deletedPlaylistProtectedCandidates = playlistProtectedCandidates.filter {
                deletedTargetURLs.contains($0.targetURL.standardizedFileURL)
            }
            try? podcastPlaylistViewModel.removeDeletedPlaylistEpisodes(
                deletedPlaylistProtectedCandidates
            )
            let handledEntryIDs = Set(deletedPlaylistProtectedCandidates.compactMap {
                PodcastPlaylistEpisodeID(episode: $0.episode)
            })
            let removedPlaylistEpisodeIDs = Set(result.deletedTargetURLs.flatMap {
                playlistEpisodeIDsByDeviceURL[$0.standardizedFileURL] ?? []
            }).subtracting(handledEntryIDs)
            try? podcastPlaylistViewModel.removeFromAllPlaylists(entryIDs: removedPlaylistEpisodeIDs)
        }

        if succeeded {
            replacementTargets = []
            if let syncingDeviceID {
                try? podcastPlaylistViewModel.markDevicePlaylistSyncCompleted(
                    deviceID: syncingDeviceID,
                    ownedPlaylistFileNames: syncExecutionViewModel.lastPlan?.ownedPodcastPlaylistFileNamesAfterSync ?? [],
                    playlistDirectoryPath: syncExecutionViewModel.lastPlan.map {
                        devicePodcastConfigurationService.relativePlaylistDirectoryPath(on: $0.device)
                    }
                )
            }
        }

        rebuildSyncPlan()
    }

    private func openSyncDialog() {
        cleanupReview = SyncCleanupReview()
        syncExecutionViewModel.clearLastResult()
        excludedCleanupDeletionTargets = []
        selectedPlaylistProtectedDeletionTargets = []
        replacementTargets = []

        if let preflight = PodcastPlaylistSyncPreflight.make(
            playlists: podcastPlaylistViewModel.playlists,
            isAvailable: { episode in
                preparationPreviewViewModel.preparedEpisode(for: episode) != nil
                    || playlistDeviceFileURL(for: episode) != nil
            }
        ) {
            pendingPlaylistSyncDownload = preflight
            return
        }

        presentSyncDialog()
    }

    private func presentSyncDialog() {
        pendingPlaylistSyncDownload = nil
        pendingPlaylistSyncDownloadFailure = nil
        rebuildSyncPlan()
        isShowingSyncDialog = true
    }

    private func removeUnavailablePlaylistEpisodesAndContinueSync(
        _ preflight: PodcastPlaylistSyncPreflight
    ) {
        pendingPlaylistSyncDownload = nil
        do {
            try podcastPlaylistViewModel.removeUnavailableEntries(for: preflight)
            presentSyncDialog()
        } catch {
            // The playlist view model exposes the save error through the existing status.
        }
    }

    private func downloadPlaylistEpisodesAndContinueSync(
        _ preflight: PodcastPlaylistSyncPreflight
    ) {
        pendingPlaylistSyncDownload = nil
        activePlaylistSyncDownload = preflight

        Task {
            await preparationPreviewViewModel.prepare(
                preflight.unavailableEpisodes,
                settings: viewModel.settings
            )
            let downloadedEpisodes = successfullyDownloadedEpisodes(
                from: preflight.unavailableEpisodes
            )
            await automaticDownloadViewModel.markDownloaded(downloadedEpisodes)
            await podcastActivityViewModel.acknowledge(downloadedEpisodes)
            showDownloadSummary(downloadedEpisodes)

            let insecureEpisodes = preflight.unavailableEpisodes.filter {
                preparationPreviewViewModel.requiresInsecureDownloadPermission(for: $0)
            }
            if !insecureEpisodes.isEmpty {
                enqueueInsecureDownloadPermissions(for: insecureEpisodes)
            }
            finishPlaylistSyncDownloadIfReady()
        }
    }

    private func finishPlaylistSyncDownloadIfReady() {
        guard let preflight = activePlaylistSyncDownload,
              insecureDownloadEpisode == nil,
              insecureDownloadQueue.isEmpty else { return }
        activePlaylistSyncDownload = nil

        let unavailableEpisodes = preflight.unavailableEpisodes.filter {
            preparationPreviewViewModel.preparedEpisode(for: $0) == nil
                && playlistDeviceFileURL(for: $0) == nil
        }
        guard !unavailableEpisodes.isEmpty else {
            presentSyncDialog()
            return
        }

        let details = unavailableEpisodes.compactMap {
            preparationPreviewViewModel.failure(for: $0)?.message
        }
        let distinctDetails = Array(Set(details)).sorted()
        pendingPlaylistSyncDownloadFailure = PodcastPlaylistSyncDownloadFailure(
            unavailableEpisodes: unavailableEpisodes,
            detail: distinctDetails.count == 1 ? distinctDetails[0] : nil
        )
    }

    private func loadSyncPreferences() {
        isEjectAfterSyncEnabled = viewModel.settings.ejectDeviceAfterSync
        isDeleteDownloadedAfterSyncEnabled = viewModel.settings.deleteDownloadedEpisodesAfterSync
    }

    private func saveSyncPreferences() {
        var settings = viewModel.settings
        settings.ejectDeviceAfterSync = isEjectAfterSyncEnabled
        settings.deleteDownloadedEpisodesAfterSync = isDeleteDownloadedAfterSyncEnabled
        viewModel.replaceSettings(settings)
    }

    private func removedEpisodeLabel(for record: RemovedEpisodeRecord) -> String {
        let removedDate = record.removedAt.formatted(date: .abbreviated, time: .omitted)
        return "Removed from MP3 player \(removedDate)"
    }

    private func episodeDurationLabel(for episode: Episode) -> String? {
        if let duration = episode.duration, duration > 0 {
            return formatEpisodeDuration(duration)
        }
        return nil
    }

    private func formatEpisodeDuration(_ duration: TimeInterval) -> String {
        let totalMinutes = max(1, Int((duration / 60).rounded()))
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60

        if hours > 0 {
            return "\(hours)h \(minutes)m"
        }
        return "\(minutes)m"
    }

    private func downloadedEpisodeLabel(for preparedEpisode: PreparedEpisode) -> String {
        let actionText = preparedEpisode.preparationAction == .passthroughMP3 ? "MP3" : "converted to MP3"
        let downloadedDate = preparedEpisode.preparedAt.formatted(date: .abbreviated, time: .omitted)
        return "Downloaded \(downloadedDate) (\(actionText))"
    }

    private func downloadedEpisodeLabel(for record: DownloadedEpisodeRecord) -> String {
        let actionText = record.preparationAction == .passthroughMP3 ? "MP3" : "converted to MP3"
        let downloadedDate = record.downloadedAt.formatted(date: .abbreviated, time: .omitted)
        return "Downloaded \(downloadedDate) (\(actionText))"
    }

    private func toggleDeletionSelection(for fileURL: URL) {
        let fileURL = fileURL.standardizedFileURL
        if manuallySelectedDeletionTargets.contains(fileURL) {
            manuallySelectedDeletionTargets.remove(fileURL)
        } else {
            manuallySelectedDeletionTargets.insert(fileURL)
        }
        rebuildSyncPlan()
    }

    private func selectIncompleteCopyForReplacement(_ fileURL: URL) {
        let fileURL = fileURL.standardizedFileURL
        replacementTargets.insert(fileURL)
        manuallySelectedDeletionTargets.remove(fileURL)
        excludedCleanupDeletionTargets.remove(fileURL)
        selectedPlaylistProtectedDeletionTargets.remove(fileURL)
        rebuildSyncPlan()
    }

    private func cleanupPlaylistEpisode(_ candidate: DeviceCleanupCandidate) -> Episode? {
        cleanupReview.episode(
            for: candidate,
            subscriptions: viewModel.podcastSubscriptions,
            knownEpisodes: podcastPreviewViewModel.allEpisodes
                + preparationPreviewViewModel.preparedEpisodes.map(\.episode)
                + podcastPlaylistViewModel.playlists.flatMap { $0.entries.map(\.episode) },
            deviceFile: playlistDeviceFileURL
        )
    }

    private func toggleCleanupPlaylist(_ candidate: DeviceCleanupCandidate, _ playlist: PodcastPlaylist) {
        guard !syncExecutionViewModel.isSyncing, !syncPlanViewModel.isPlanning,
              syncPlanViewModel.plan != nil,
              let episode = cleanupPlaylistEpisode(candidate) else { return }
        guard cleanupReview.togglePlaylist(
            for: episode, candidate: candidate, playlist: playlist, playlists: podcastPlaylistViewModel,
            isAutomaticallyIncluded: podcastPlaylistPresentationViewModel.presentation
                .automaticPlaylistIDs(containing: episode).contains(playlist.id),
            excludedCleanupTargets: &excludedCleanupDeletionTargets,
            manualDeletionTargets: &manuallySelectedDeletionTargets,
            protectedDeletionTargets: &selectedPlaylistProtectedDeletionTargets
        ) else { return }
        rebuildSyncPlan()
    }

    private func toggleCleanupDeletionSelection(for fileURL: URL) {
        let fileURL = fileURL.standardizedFileURL
        let isCurrentlySelected = syncPlanViewModel.plan?.actions.contains(where: { action in
            guard case .deleteFromDevice(let targetURL, _) = action else { return false }
            return targetURL.standardizedFileURL == fileURL
        }) == true

        if syncPlanViewModel.plan?.playlistProtectedCleanupCandidates.contains(where: { $0.id == fileURL }) == true {
            togglePlaylistProtectedDeletionSelection(for: fileURL)
            return
        }
        if isCurrentlySelected {
            excludedCleanupDeletionTargets.insert(fileURL)
            manuallySelectedDeletionTargets.remove(fileURL)
        } else {
            excludedCleanupDeletionTargets.remove(fileURL)
        }
        rebuildSyncPlan()
    }

    private func togglePlaylistProtectedDeletionSelection(for fileURL: URL) {
        let fileURL = fileURL.standardizedFileURL
        let isCurrentlySelected = syncPlanViewModel.plan?.actions.contains(where: { action in
            guard case .deleteFromDevice(let targetURL, _) = action else { return false }
            return targetURL.standardizedFileURL == fileURL
        }) == true

        if isCurrentlySelected {
            selectedPlaylistProtectedDeletionTargets.remove(fileURL)
            manuallySelectedDeletionTargets.remove(fileURL)
        } else {
            selectedPlaylistProtectedDeletionTargets.insert(fileURL)
        }
        rebuildSyncPlan()
    }

    private func presentOtherAudioReview() {
        guard deviceViewModel.selectedDevice != nil else { return }
        isShowingOtherAudioReview = true

        if !deviceLibraryViewModel.hasOtherAudio {
            startOtherAudioReview()
        }
    }

    private func startOtherAudioReview() {
        selectedOtherAudioDeletionTargets = []
        Task {
            await deviceLibraryViewModel.reviewOtherAudio(on: deviceViewModel.selectedDevice)
            pruneOtherAudioDeletionTargets()
        }
    }

    private func finishOtherAudioReviewPresentation() {
        if deviceLibraryViewModel.isReviewingOtherAudio {
            deviceLibraryViewModel.cancelOtherAudioReview()
        }
        selectedOtherAudioDeletionTargets = []
    }

    private func toggleOtherAudioDeletionSelection(for fileURL: URL) {
        let fileURL = fileURL.standardizedFileURL
        if selectedOtherAudioDeletionTargets.contains(fileURL) {
            selectedOtherAudioDeletionTargets.remove(fileURL)
        } else {
            selectedOtherAudioDeletionTargets.insert(fileURL)
        }
    }

    private func deleteSelectedOtherAudio(_ selectedFiles: Set<URL>) {
        deviceLibraryViewModel.deleteOtherAudioFiles(
            selectedFiles,
            on: deviceViewModel.selectedDevice
        )
        selectedOtherAudioDeletionTargets = selectedFiles.intersection(Set(deviceLibraryViewModel.otherAudioFiles))
    }

    private func pruneManualDeletionTargets() {
        let allKnownFiles = Set(
            viewModel.podcastSubscriptions
                .flatMap { deviceLibraryViewModel.files(for: $0) }
                .map(\.standardizedFileURL)
        )
        manuallySelectedDeletionTargets = manuallySelectedDeletionTargets.intersection(allKnownFiles)
    }

    private func pruneOtherAudioDeletionTargets() {
        let allOtherAudioFiles = Set(deviceLibraryViewModel.otherAudioFiles.map(\.standardizedFileURL))
        selectedOtherAudioDeletionTargets = selectedOtherAudioDeletionTargets.intersection(allOtherAudioFiles)
    }

    private var selectedDevicePodcastDirectoryPath: String? {
        guard let selectedDevice = deviceViewModel.selectedDevice else { return nil }
        return devicePodcastConfigurationService.relativePodcastDirectoryPath(on: selectedDevice)
    }

    private var selectedDevicePlaylistDirectoryPath: String? {
        guard let selectedDevice = deviceViewModel.selectedDevice else { return nil }
        return devicePodcastConfigurationService.relativePlaylistDirectoryPath(on: selectedDevice)
    }

    private func saveSettings(
        _ updatedSettings: AppSettings,
        podcastDirectoryPath: String?,
        playlistDirectoryPath: String?,
        migrationPlan: DevicePodcastDirectoryMigrationPlan?
    ) throws {
        guard hasLoadedEpisodeState else {
            throw AppDataReloadError(message: "Episode history is unavailable. Restart the app or restore a backup before changing settings.")
        }
        var updatedDevice: DeviceInfo?
        if let podcastDirectoryPath,
           let selectedDevice = deviceViewModel.selectedDevice {
            if let migrationPlan {
                updatedDevice = try devicePodcastDirectoryMigrationService.execute(
                    migrationPlan,
                    subscriptions: viewModel.podcastSubscriptions,
                    playlistState: podcastPlaylistViewModel.library.deviceStates[selectedDevice.id],
                    playlistDirectoryPath: playlistDirectoryPath
                )
            } else if let playlistDirectoryPath {
                updatedDevice = try devicePodcastConfigurationService.saveDirectoryPaths(
                    podcastDirectoryPath: podcastDirectoryPath,
                    playlistDirectoryPath: playlistDirectoryPath,
                    on: selectedDevice
                )
            } else {
                updatedDevice = try devicePodcastConfigurationService.savePodcastDirectoryPath(
                    podcastDirectoryPath,
                    on: selectedDevice
                )
            }
        }

        if let updatedDevice {
            deviceViewModel.replaceDevice(updatedDevice)
            rebuildSyncPlan()
        }

        let previousAutomaticDownloadLimit = viewModel.settings.automaticDownloadLimit
        viewModel.replaceSettings(updatedSettings)
        Task {
            await automaticDownloadViewModel.applyPreferences(
                subscriptions: viewModel.podcastSubscriptions,
                limit: updatedSettings.automaticDownloadLimit
            )
            if previousAutomaticDownloadLimit == .off,
               updatedSettings.automaticDownloadLimit != .off {
                let activatedSubscriptionIDs = Set(viewModel.podcastSubscriptions.compactMap {
                    subscription in
                    subscription.isEnabled && subscription.includesInAutomaticDownloads
                        ? subscription.id
                        : nil
                })
                await activateAutomaticDownloads(
                    for: activatedSubscriptionIDs,
                    limit: updatedSettings.automaticDownloadLimit
                )
            }
        }
        appearancePreference?.wrappedValue = updatedSettings.appearancePreference

        if podcastDirectoryPath != nil {
            Task {
                await deviceViewModel.refresh()
                await refreshDeviceLibrary()
            }
        }
    }

    private func makePodcastDirectoryMigrationPlan(
        _ podcastDirectoryPath: String?
    ) throws -> DevicePodcastDirectoryMigrationPlan? {
        guard let podcastDirectoryPath,
              let selectedDevice = deviceViewModel.selectedDevice else {
            return nil
        }

        let managedFileURLs = viewModel.podcastSubscriptions.flatMap {
            deviceLibraryViewModel.files(for: $0)
        }
        return try devicePodcastDirectoryMigrationService.makePlan(
            podcastDirectoryPath: podcastDirectoryPath,
            on: selectedDevice,
            managedFileURLs: managedFileURLs,
            subscriptions: viewModel.podcastSubscriptions,
            playlistState: podcastPlaylistViewModel.library.deviceStates[selectedDevice.id]
        )
    }

    private func shouldConfirmPodcastDirectoryCreation(_ podcastDirectoryPath: String?) throws -> Bool {
        guard let podcastDirectoryPath,
              let selectedDevice = deviceViewModel.selectedDevice else {
            return false
        }

        return try !devicePodcastConfigurationService.podcastDirectoryExists(podcastDirectoryPath, on: selectedDevice)
    }

    private func shouldConfirmPlaylistDirectoryCreation(_ playlistDirectoryPath: String?) throws -> Bool {
        guard let playlistDirectoryPath,
              let selectedDevice = deviceViewModel.selectedDevice else {
            return false
        }

        return try !devicePodcastConfigurationService.playlistDirectoryExists(
            playlistDirectoryPath,
            on: selectedDevice
        )
    }

    private func relativeDevicePodcastPath(for fileURL: URL) -> String {
        guard let podcastDirectoryURL = deviceViewModel.selectedDevice?.podcastDirectoryURL.standardizedFileURL else {
            return fileURL.lastPathComponent
        }

        let filePath = fileURL.standardizedFileURL.path
        let podcastDirectoryPath = podcastDirectoryURL.path
        guard filePath.hasPrefix(podcastDirectoryPath) else {
            return fileURL.lastPathComponent
        }

        return String(filePath.dropFirst(podcastDirectoryPath.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

}

struct PendingPlaylistDownload {
    let episode: Episode
    let playlistID: PodcastPlaylist.ID
    let playlistName: String
}

struct PendingPlaylistEpisodeAction {
    let episode: Episode
    let playlists: [PodcastPlaylist]
    let deviceFileURL: URL?

    var playlistDescription: String {
        switch playlists.count {
        case 0:
            return "no playlists"
        case 1:
            return "“\(playlists[0].name)”"
        case 2:
            return "“\(playlists[0].name)” and “\(playlists[1].name)”"
        default:
            return "\(playlists.count) playlists"
        }
    }
}

private struct PodcastPlaylistAlertsModifier: ViewModifier {
    @State private var syncChoiceToContinue: (PodcastPlaylistSyncPreflight, PodcastPlaylistSyncChoice)?
    @Binding var pendingPlaylistDeletion: PodcastPlaylist?
    @Binding var pendingDownload: PendingPlaylistDownload?
    @Binding var pendingSyncDownload: PodcastPlaylistSyncPreflight?
    @Binding var pendingSyncDownloadFailure: PodcastPlaylistSyncDownloadFailure?
    @Binding var pendingLocalDownloadDeletion: PendingPlaylistEpisodeAction?
    @Binding var pendingDeviceRemoval: PendingPlaylistEpisodeAction?
    let onDeletePlaylist: (PodcastPlaylist) -> Void
    let onDownloadAndAdd: (PendingPlaylistDownload) -> Void
    let onDownloadAndContinueSync: (PodcastPlaylistSyncPreflight) -> Void
    let onRemoveFromPlaylistAndContinueSync: (PodcastPlaylistSyncPreflight) -> Void
    let onContinueSyncWithoutDownload: () -> Void
    let onDeleteLocalDownload: (PendingPlaylistEpisodeAction) -> Void
    let onRemoveFromDevice: (PendingPlaylistEpisodeAction) -> Void

    func body(content: Content) -> some View {
        content
            .alert(
                "Delete Playlist?",
                isPresented: isPresenting($pendingPlaylistDeletion),
                presenting: pendingPlaylistDeletion
            ) { playlist in
                Button("Cancel", role: .cancel) {}
                Button("Delete Playlist", role: .destructive) { onDeletePlaylist(playlist) }
            } message: { playlist in
                Text("Delete “\(playlist.name)”? Its episodes and downloads will not be deleted.")
            }
            .alert(
                "Download Episode?",
                isPresented: isPresenting($pendingDownload),
                presenting: pendingDownload
            ) { request in
                Button("Cancel", role: .cancel) {}
                Button("Download and Add") { onDownloadAndAdd(request) }
            } message: { request in
                Text("“\(request.episode.title)” must be downloaded before it can be added to “\(request.playlistName).”")
            }
            .sheet(isPresented: isPresenting($pendingSyncDownload), onDismiss: {
                guard let (preflight, choice) = syncChoiceToContinue else { return }
                syncChoiceToContinue = nil
                choice.perform(
                    download: { onDownloadAndContinueSync(preflight) },
                    remove: { onRemoveFromPlaylistAndContinueSync(preflight) },
                    skip: onContinueSyncWithoutDownload
                )
            }) {
                if let preflight = pendingSyncDownload {
                    PodcastPlaylistSyncPreflightView(preflight: preflight) { choice in
                        syncChoiceToContinue = (preflight, choice)
                        pendingSyncDownload = nil
                    }
                }
            }
            .alert(
                pendingSyncDownloadFailure?.title ?? "Episodes Couldn’t Be Downloaded",
                isPresented: isPresenting($pendingSyncDownloadFailure),
                presenting: pendingSyncDownloadFailure
            ) { _ in
                Button("Cancel", role: .cancel) {}
                Button("Continue Without Them") { onContinueSyncWithoutDownload() }
            } message: { failure in
                Text(failure.message)
            }
            .alert(
                "Delete Download?",
                isPresented: isPresenting($pendingLocalDownloadDeletion),
                presenting: pendingLocalDownloadDeletion
            ) { request in
                Button("Cancel", role: .cancel) {}
                Button("Delete Download", role: .destructive) { onDeleteLocalDownload(request) }
            } message: { request in
                Text("“\(request.episode.title)” is in \(request.playlistDescription). Deleting its only available download will also remove it from those playlists.")
            }
            .alert(
                "Remove Episode from MP3 Player?",
                isPresented: isPresenting($pendingDeviceRemoval),
                presenting: pendingDeviceRemoval
            ) { request in
                Button("Cancel", role: .cancel) {}
                Button("Remove", role: .destructive) { onRemoveFromDevice(request) }
            } message: { request in
                Text("“\(request.episode.title)” is in \(request.playlistDescription). A successful sync will remove it from the MP3 player and those playlists.")
            }
    }

    private func isPresenting<Value>(_ binding: Binding<Value?>) -> Binding<Bool> {
        Binding(
            get: { binding.wrappedValue != nil },
            set: { if !$0 { binding.wrappedValue = nil } }
        )
    }
}

private struct EpisodeStatus {
    let preparedEpisode: PreparedEpisode?
    let downloadedRecord: DownloadedEpisodeRecord?
    let removedRecord: RemovedEpisodeRecord?
    let preparationFailure: PreparationFailure?
    let deviceFileURL: URL?
}
