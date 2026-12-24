# Simple Podcast Manager Architecture

## Summary

Simple Podcast Manager is a native Swift macOS app. It uses `SwiftUI` for the UI and an in-process sync engine for feeds, device validation, planning, file operations, and eject behavior. An external `ffmpeg` executable handles optional non-MP3 conversion.

The architecture should stay simple:

- one app
- one language
- one sync engine in process
- one explicit safety model

## System Design

The app has two layers:

- `UI layer`: configuration, device state, sync controls, progress, results
- `Core layer`: feed fetch, episode selection, conversion, sync planning, execution, direct device deletion, eject

The UI should not contain sync logic. It should call focused core services and render progress updates.

## UI and Interaction Conventions

The canonical product term is **podcast**. Swift types, properties, functions, tests, comments, and user-facing copy should use that term for a managed podcast. **RSS feed** is reserved for the underlying XML document, URL, parser, request, and cache. **Subscription** is reserved for the saved relationship or portable OPML data. **Show** is not a synonym for podcast.

Interaction roles should remain semantic and native:

- `Button` performs an app action.
- `Link` opens a URL.
- `Toggle` represents persistent or selectable on/off state, including checkbox lists.
- `HoverIconButton` and `HoverIconMenu` provide the shared 28-point compact toolbar treatment, hover feedback, help text, and accessibility naming.
- Primary workflow actions use text buttons. Dialogs put Cancel or Close before the trailing primary action.
- Destructive emphasis is reserved for destructive actions and confirmation states.

Controls must communicate that they are interactive through a standard macOS affordance, hover or pressed feedback, or a visible selected state. Icon-only controls always require descriptive help and accessibility labels. Related screens should use matching spacing, capitalization, action wording, dialog hierarchy, and footer placement.

Swift-facing terminology can improve without breaking stored data. Existing JSON keys, backup filenames, database migration names, and SQLite table names remain stable unless an explicit backward-compatible migration is implemented and tested. Legacy storage identifiers should be isolated at persistence boundaries and accompanied by a compatibility comment.

The complete implementation and review checklist lives in `AGENTS.md` under **UI, UX, and Terminology Standards**.

## Main Modules

### UI Layer

- `SimplePodcastManagerApp`: app lifecycle and main window setup
- `MainView`: primary single-window interface; switches between Podcasts and Playlists, and shows device status and the last completed sync
- `PodcastSidebarView`: podcast selection; remembered name or publication-recency sorting through a compact split control with separate criterion and direction actions; and grouped refresh, edit, and remove actions for the selected podcast
- `PodcastEditorView`: search for, add, and edit podcasts through Podcast Index or a direct RSS feed URL
- `OPMLImportReviewView`: review standard OPML subscriptions before adding them
- `SettingsView`: larger settings sheet with General, Downloads, Device, and Advanced sidebar pages; one `SettingsDraft` retains unsaved preferences across navigation, and a shared Save/Cancel footer applies or discards the draft. Downloads groups MP3 metadata; Advanced contains FFmpeg, HTTP download permissions, and app data backup and restore; Device groups both device folders while keeping folder creation and migration confirmations intact. Pages use a bounded content width and consistently spaced fields; folder selectors stay compact. Save is enabled only when normalized draft values differ from the initial settings, device folders, or available update preference. Device context appears below the page heading; compact paths provide full-value tooltips and copying. Backup and restore actions are visually separated. Existing setting labels and explanatory wording are preserved except for the consolidated disconnected-device guidance.
- `PodcastPreviewViewModel`: load cached feed data and refresh RSS feeds
- `PodcastRefreshCoordinator`: coordinate refresh results, podcast activity, and automatic episode preparation behind testable dependency boundaries
- `PodcastSearchViewModel`: manage an explicit Podcast Index search without persisting directory results
- `PreparationPreviewViewModel`: own one shared queue for manual and automatic downloads, with at most three active preparations, per-episode cancellation, immediate completion updates, and local download history
- `SyncWorkflow`: apply completed-action removal history after every sync attempt; acknowledge episodes and clean up only the reviewed local downloads after full success
- `AppDataWorkflow`: share startup/restore snapshot application and report restore success only after configuration and episode state reload
- `AutomaticDownloadViewModel`: plan automatic downloads after successful feed refreshes and persist feed baselines
- `PodcastActivityViewModel`: maintain independent new-episode and last-publication state for sidebar indicators
- `PodcastPlaylistViewModel`: create, configure, rename, delete, order, and persist playlists, their automatic settings, and per-device file ownership state. The missing-episode sync sheet lists all unavailable episode titles in a scrolling area and offers a native single-choice selector for downloading again, removing membership, or skipping this sync. Cancel dismisses without changes; Continue dispatches the selected action after dismissal. The removal choice can remove the reviewed unavailable manual entries from their affected playlists in one save before opening sync review; a failed save preserves membership and stops continuation.
- `PodcastPlaylistPresentationViewModel`: resolve automatic membership and playlist counts asynchronously after source data changes so library navigation never performs device matching or whole-library playlist resolution
- `SyncDialogView`: review the plan in one shared scrolling area. Planned actions start expanded; cleanup and playlist-protected episodes start collapsed, with counts in each disclosure heading. Expansion survives selection-driven replanning. Cleanup rows share the Podcast panel’s playlist menu, whose native checked items indicate both manual and automatic membership. Unchecking removes membership and records an automatic exclusion when applicable; checking adds manual membership and clears matching exclusions. The menu tooltip names all included playlists; successful membership edits persist immediately and clear deletion selection. `SyncCleanupReview` keeps newly protected rows in their original position for the current review, while later reviews use the normal protected section. Failed playlist saves leave deletion selection unchanged. The summary, deletion notice, and trailing Close/Sync actions stay outside the scrolling content; selection and execution semantics are unchanged.
- `SyncPlanViewModel`: build the full-device plan shown before execution
- `SyncExecutionViewModel`: execute the selected plan and expose progress in the sync dialog
- `SyncCompletionNotifier`: request native notification permission when a reviewed sync starts and post a “Sync complete” notification with the standard macOS notification sound only when execution succeeds while the app is inactive. Failed attempts never announce success; notification denial or delivery errors never fail a sync. Unbundled development runs skip UserNotifications; banner verification requires the isolated packaged development app.
  At completion, the body summarizes nonzero copied, deleted, and verified already-on-device episode counts plus updated and deleted playlist counts, with each nonzero category on its own • bulleted line and “episode”/“episodes” included for copies and deletions. It adds a final bulleted line reading “Device ejected.” only after successful eject. Notification permission is checked again without prompting before comparing the frontmost process with this app's PID, falling back to AppKit's activation flag only when macOS cannot identify a frontmost app. Scoped system logs record permission, focus, and submission outcomes for delivery diagnosis.
- `DeviceViewModel`: monitor device availability and selected target
- `DeviceLibraryViewModel`: inspect app-managed files already on the selected device
- `AppUpdater`: app-target wrapper around Sparkle for installed-app updates; disabled for all development builds, including packaged dev apps

### Core Layer

- `FeedResolving`: validate an edited RSS feed before replacing a working subscription and return its parsed cache entry
- `PodcastSearching` and `PodcastIndexSearchService`: discover RSS feed URLs through Podcast Index's keyless search endpoint
- `FeedService`: refresh, cache, and parse saved RSS subscriptions
- `FeedCacheStore`: persist parsed feed snapshots and HTTP validators per subscription
- `AutomaticDownloadPlanner`: identify newly observed episodes and apply the per-podcast download limit
- `AutomaticDownloadStateStore`: persist observed and pending episode IDs per subscription
- `PodcastActivityPlanner` and `PodcastActivityStateStore`: detect new feed prefixes, preserve conservative baselines, and persist activity in indexed SQLite rows
- `OPMLSubscriptionService`: parse, validate, de-duplicate, and export standard OPML subscription lists
- `DownloadService`: download episode media into the app's local media workspace
- `AudioConversionService`: convert unsupported input to MP3 using `ffmpeg`
- `DeviceService`: discover mounted devices, validate target paths, optionally eject
- `SyncPlanner`: calculate copy, skip, selected per-podcast retention cleanup, manual delete, playlist write/delete, and eject actions; verify the complete plan fits; and order selected deletions before copies
- `SyncExecutor`: perform scoped media copies/deletes and SPM-owned playlist writes/deletes on the device
- `SafetyValidator`: verify all device paths before any mutation

### Domain Models

The core domain models are:

- `PodcastSubscription`
- `Episode`
- `DeviceInfo`
- `SyncAction`
- `SyncPlan`
- `AppSettings`
- `SyncResult`
- `PodcastPlaylist` and `PodcastPlaylistLibrary`

## Data Flow

Expected runtime flow:

1. The app loads persisted podcast subscriptions and settings off the main actor without selecting a podcast, then concurrently loads cached feed previews, one SQLite startup snapshot, and mounted-device discovery. Cached episodes can render as soon as their cache read finishes. Network refresh and device inventory then proceed independently in the background.
2. The user adds a podcast by searching Podcast Index and selecting a result, or by entering an RSS feed URL directly.
3. The app validates the RSS document before creating a `PodcastSubscription` and caches the resolved metadata and episodes. Invalid documents remain in the editor with an error and do not create a library entry.
4. `DeviceService` monitors mounted volumes and identifies valid candidates.
5. `PodcastRefreshCoordinator` applies each refresh consistently to podcast activity and automatic-download planning; failed podcast refreshes do not advance either baseline. The user downloads episodes manually, or automatic-download settings prepare new episodes.
6. The user clicks `Sync`.
7. `SyncPlanViewModel` builds the full-device plan:
   - validate device
   - combine dated app-managed device episodes with dated episodes planned for copy, then identify existing files beyond the configured per-podcast retention limit; explicit playlist membership protects an episode from this cleanup
   - exclude any cleanup candidates the user unchecked in the current review
   - separately show older episodes kept beyond the retention limit by playlists; leave them unselected unless the user explicitly chooses to delete both the device file and its playlist membership
   - when an existing device copy has an unexpected size, offer an in-dialog recovery action that selects that exact app-managed file for deletion and recopies the prepared episode in the same reviewed plan; refresh the dialog with the replacement plan and a persistent ready confirmation on success, or keep it open with the specific planning failure on error
   - build a `SyncPlan`
   - build UTF-8 M3U files from the projected post-sync device contents, using portable relative backslash paths
   - show planned copies, skips, deletions, playlist updates, and optional eject
8. `SyncExecutionViewModel` executes the plan:
   - copy prepared MP3 files
   - delete selected app-managed device files
   - write or remove only validated SPM-owned playlist files directly under the configured playlist directory
   - optionally eject after success
9. Progress and result state are rendered in the UI.

The episode grid combines the latest feed entries with locally prepared downloads for the selected podcast. It deduplicates by episode ID within that subscription, prefers current RSS metadata, and uses newest-first ordering. Downloaded episodes absent from known feed data receive the neutral “No longer in current feed” label and retain the usual local-download and device-removal controls. Loading or failed feed refreshes do not establish that an episode was removed. Download history without a local file adds no rows; after removing a retained local download, any device-only copy remains accessible in “Older episodes on MP3 player.” This merged list is for display and device matching; RSS activity and automatic-download decisions continue to use feed entries only.

The episode list supplies the complete merged catalogue to SwiftUI’s native `List` using stable episode identifiers. SwiftUI loads rows as needed while scrolling; there is no application-managed pagination, page-size preference, or load-more trigger.

Podcast activity is separate from automatic downloads. Existing podcasts establish a no-badge baseline, and only episodes ahead of a previously observed episode are normally considered new. Podcast selection does not change activity state. A successful manual or automatic download acknowledges that episode, and a fully successful sync acknowledges prepared episodes copied or already present. New-episode badges are withheld while a refresh and its automatic downloads are active, then the sidebar shows blue new-episode text only for episodes that remain unacknowledged; an orange inactive label is shown when applicable, and refresh errors take precedence. RSS feed URL changes establish a fresh baseline. Activity state is included in app-data backups.

The main view constructs its refresh coordinator from the currently retained SwiftUI state models when needed. It must not capture temporary model instances in the view initializer: SwiftUI can recreate the view while retaining its original state, leaving refresh results disconnected from the visible episode list.

Refresh and download status have distinct presentation responsibilities. The lower-left podcast footer owns library-level refresh progress and the durable outcome. While feeds load it shows completed-versus-total podcast checks. Afterward it uses adaptive counters for the current still-new count, successful downloads, and actionable failures: short labeled counters when space allows, icon-and-number counters at narrow widths, and `Up to date` when there is nothing to review. Checked and discovered totals remain in the expandable details instead of lengthening the collapsed footer.

Successful manual downloads reconcile that durable outcome immediately by moving the matching episode from still-new to downloaded. Its semantic colors follow the rest of the app: blue for still-new state, green for successful downloads, orange for warnings, and neutral text for refresh completion. Every counter also has an icon, tooltip, and accessibility label so color is never the only signal.

The status beside the Device section owns only active media preparation and download work and disappears when that work finishes. Do not duplicate live download progress between the two locations or rely on transient podcast-row badge changes to explain a large-library refresh.

The plan shown to the user is the plan executed by the app. The executor also retains exactly completed actions when a later copy, metadata cleanup, or eject fails. Removal history uses those completed deletions even after a partial failure. Local download cleanup and activity acknowledgement require full success; cleanup includes only episodes covered by the reviewed plan and leaves unrelated or newly completed downloads intact.

Every successful sync finishes by removing verified AppleDouble sidecars matching new and retained SPM-managed episode files, before automatic eject when enabled. `SyncPlan` carries the existing ownership inventory so this also repairs devices when no downloads need copying; copy destinations are included and episodes selected for removal are excluded. Playlist writes and owned playlist removals also remove their exact matching sidecars. The executor validates exact paths, rejects symlinks and non-regular files, and verifies the AppleDouble version and entry bounds before deleting a matching `._` file. It does not scan or clean unrelated files, orphan episode sidecars, directories, or other device folders. A cleanup failure preserves completed transfers, reports incomplete sync, and prevents automatic eject. The copy implementation, embedded MP3 metadata, and separate manual-eject action are unchanged. This addresses reproduced sidecar-related playlist failures without imposing an unsupported filename-length limit. See [the AppleDouble sidecar investigation and design decision](docs/APPLEDOUBLE_SIDECAR_ISSUE.md) for the observations, limits of the diagnosis, and regression requirements.

## Podcast Download Security

On refresh, a valid channel artwork URL from RSS supersedes the saved URL. Missing or invalid artwork leaves the previous URL in place. The library stores one successfully decoded thumbnail per podcast alongside its feed cache, scoped to the subscription ID and RSS URL. A failed fetch or invalid replacement leaves that thumbnail available across launches. Removing the podcast clears its thumbnail. Search results use only the shared in-memory thumbnail cache and HTTP caching.

Episode audio and artwork use HTTPS whenever possible. When a feed publishes an HTTP URL, the app first tries the equivalent HTTPS URL. HTTPS URLs that redirect to HTTP are also treated as insecure.

If the secure attempt fails, the UI asks before downloading over HTTP. A one-time approval covers that episode's audio and artwork and allows its podcast artwork to load for the current app session. The user may instead save an app-wide preference in Settings. The main app keeps App Transport Security enabled; approved HTTP fallbacks use the system `curl` executable with only HTTP and HTTPS protocols permitted. RSS feeds, Sparkle updates, and unapproved downloads remain protected by ATS.

## Podcast Subscriptions

Subscriptions are RSS-first. The add/edit flow captures a feed URL, resolves title and artwork metadata from the feed, and stores the subscription. When an RSS refresh changes a podcast title, the current title is updated and the previous title is retained as an identity alias so existing app-managed device folders and filenames remain recognizable.

New subscriptions default to a Podcast Index search. Search requests use the documented keyless HTTPS endpoint, are made only when the user submits a query, and use an ephemeral URL session without a response cache. Each request has a 15-second timeout and failures require an explicit user retry. Search results are discovery hints only: selecting a result supplies its RSS feed URL to the normal new-subscription flow, and the feed itself remains authoritative for stored title, artwork, description, and episodes. Results matching a subscription's normalized feed URL or title are marked as already added and cannot be selected. The persistence boundary also rejects common aliases of an existing web feed URL, including HTTP/HTTPS, default-port, trailing-slash, and fragment differences. HTTP search-result artwork is not loaded. Manual feed URL entry remains available when search is unavailable or a feed is absent from the index.

The app expects RSS and calls FeedKit's RSS-specific parser directly. It does not use FeedKit's universal format detection.

The new-subscription flow should be:

- user enters an RSS feed URL
- the app validates and stores the URL immediately with a temporary title derived from its host
- the editor closes and the new podcast displays a loading state
- a background refresh fetches episodes and replaces the temporary title, artwork, and description with RSS metadata
- later refreshes can update the stored title and artwork if the feed changes

Editing an existing subscription remains validate-before-save. The app resolves the edited URL before replacing a working subscription, so an invalid edit cannot discard previously working feed data.

OPML import is subscription-only: it validates HTTP(S) feed URLs, skips subscriptions already present and duplicates within the file, then lets normal feed refresh resolve current feed metadata. OPML export contains only feed titles and URLs, keeping local downloads, settings, and history out of a portable subscription list.

Manual entry and OPML import share the same atomic subscription persistence and targeted background-refresh path. A manual entry is a batch of one; an OPML import is a batch of many. Only newly added subscriptions are refreshed, and existing preview data remains visible.

## Feed Refresh And Cache

Feed refresh should be fast on startup and polite to RSS hosts.

The app keeps a derived feed cache under app support:

- `feed-cache/<subscription-id>.json`

Each cache file stores:

- subscription ID and RSS URL
- fetched-at date
- HTTP `ETag` and `Last-Modified` validators when the host provides them
- parsed feed summary metadata, including title, artwork, and description
- parsed episode metadata, including RSS `itunes:duration` and episode description when present

Startup loads cached parsed feeds immediately so the episode list can appear before network refresh finishes. A background refresh still runs after startup.

Enabled feeds refresh with a small concurrency limit. This avoids serial network waits when several subscriptions are configured without opening an unbounded number of connections.

Older cached summaries that could have pinned a stale artwork URL skip HTTP validators until the first successful full refresh. Later refreshes resume conditional requests.

Refresh behavior:

- send `If-None-Match` when a cached `ETag` exists
- send `If-Modified-Since` when a cached `Last-Modified` exists
- use cached parsed data when the server returns `304 Not Modified`
- parse and replace the cache when the server returns a fresh `200 OK` feed
- if refresh fails and a cache exists, keep showing cached episodes and surface a feed issue that names the saved feed date
- if refresh fails and no cache exists, show the refresh failure with no feed preview data

The feed cache is derived data. It should not be included in app data export/import, and deleting or retargeting a subscription should remove its stale cache file.

## Local Persistence

Development data is isolated by `AppIdentity`: source runs, bundles inside a checkout, explicitly marked development apps, and unmarked bundles use `[checkout]/.dev-data/SimplePodcastManager`. A containing checkout takes precedence over the compiled source path so separate worktrees remain isolated. Only `.app` bundles marked `SPMDistributionBuild=true`, outside any checkout, and without a development marker may use the existing user Application Support directory. This routing covers configuration, SQLite, RSS cache, prepared media, and backup services; development never imports or copies production data.

`scripts/build-dev.sh` creates `dist/dev/Simple Podcast Manager Dev.app` with `SPMDevelopmentBuild=true`, a checkout-specific bundle identifier and preference domain, and no update feed. It uses the native Swift build engine to preserve the actual SDK metadata. `scripts/build-release.sh` explicitly marks distribution artifacts; `verify-release.sh` rejects development markers. Release artifacts must not be launched for development checks.

Small configuration data remains in `config.json`. Growing episode state is stored in `episodes.sqlite3` through GRDB and the SQLite library supplied by macOS:

- prepared episodes
- download history
- removal history
- automatic-download baselines and pending episodes
- podcast activity, including observed and new episode IDs
- playlist definitions, ordered explicit episode snapshots, automatic settings and exclusions, accumulated recent-download snapshots, and per-device playlist ownership and tombstones

Each record is keyed by subscription and episode identity. New and updated records use transactional upserts instead of rewriting an entire history file. Database setup, legacy import, and large reads run outside the main actor.

Startup and backups share one `EpisodeStateSnapshot` read of prepared episodes, download history, removal history, automatic-download state, and podcast activity in a consistent SQLite transaction. Failed startup snapshot reads keep history-dependent workflows disabled and report a retry message; they never establish empty activity/download baselines.

A successful restore resets an open Settings draft and its saved baseline, including when restored preferences equal the previous saved values. Restore is unavailable while refresh, download, or sync work is active, and reload failures remain visible instead of reporting successful restoration.

The UI builds keyed indexes for feed episodes and per-episode status so SwiftUI rendering does not repeatedly scan growing history arrays.

On first use, the database imports `prepared-episodes.json`, `downloaded-episodes.json`, and `removed-episodes.json` in one transaction. Automatic-download state uses a separate one-time import so upgrades from development builds can retain `automatic-downloads.json`. Import markers are written only after every source file decodes and every row is stored. The source JSON files remain available for recovery and are not imported again.

New app data backups are format-version-2 JSON directories. They include configuration, prepared/download/removal records, automatic-download state, podcast activity, and playlist definitions. Restore still accepts format-version-1 backups, treating the absent playlist file as an empty library, validates the complete backup before changing live data, and writes all episode state in one database transaction.

## Playlists

Playlists are available to all users through library navigation, episode actions, menus, and shortcuts. Playlist sync and cleanup protection always participate in planning. The retired `showsPlaylistsBeta` settings key is ignored when loading older configurations and omitted on save; playlist definitions and per-device ownership records remain unchanged. Playlists use one flexible model rather than separate manual and smart types. Every playlist can contain explicitly added episodes in a user-controlled order and can optionally add matching episodes automatically. Each definition also stores a user-selected icon from a small curated set; playlists saved before icon selection was introduced use the music-note default.

The new-playlist and edit-playlist sheets can choose that icon and enable or disable automatic additions without creating a separate playlist type or affecting explicit entries.

Adding an episode from the Podcasts view requires a prepared local file or matching device copy. If neither exists, that view offers to download it and commits membership only after preparation succeeds. Existing playlist entries can be added to other playlists or pinned while offline using their saved episode snapshots; missing audio is handled by the existing playlist sync preflight. Removing the last available local copy warns that the episode will also leave every playlist; removing a device copy warns before staging that removal. Successful device deletion removes the corresponding explicit membership, while deleting only the local preparation after a successful sync preserves membership because the device copy remains usable.

Explicit entries keep a snapshot of episode identity and metadata so they survive feed refreshes. Their ordering is user controlled through direct row dragging. Both explicit and automatic playlist rows reuse the Podcasts view's playlist membership menu, including checked automatic membership and its exclusion behavior. Adding to another playlist preserves the source playlist's membership; only explicitly unchecking a playlist removes membership there. An explicit entry protects its device file from automatic retention cleanup. Each automatically added row has a pin action that promotes the episode to this manually added, ordered section, where it no longer counts toward the automatic limit. Pinning remains enabled when the device is disconnected and no local audio is available.

When explicit playlist protection keeps an older device episode beyond the configured per-Podcast cleanup limit, the Sync review shows it under **Older Episodes Kept by Playlists**. This section is absent when there are no qualifying protected episodes, including when no playlists exist. Its entries are unselected by default. Selecting one adds its exact validated device file to the reviewed deletion plan; only a completed deletion removes explicit membership and adds automatic-rule exclusions so the episode cannot immediately return. Cancellation and failed deletions leave playlist state unchanged.

The playlist editor exposes one automatic rule: choose one or more Podcasts whose downloaded episodes should be included, with an optional latest-episode count. The app display resolves persisted download snapshots even when no device is connected, preferring current feed metadata for episodes that are downloaded locally or matched on the selected device and adding read-only snapshots of older app-managed device files outside the current RSS window. Device-only snapshots are checked against a mounted inventory and completed deletions remove their cached entries. Offline snapshot rows remain visible but show as unavailable when neither a local nor mounted-device copy can be played. Those entries appear after explicit entries, newest first across the combined Podcast selection, and remain subject to retention cleanup.

Playlist presentation resolves availability off the main actor and retains one completed availability result. Playlist-only edits reuse that result, while changes to subscriptions, episode metadata, prepared episode identities, download snapshots, device inventory, planned removals, or replacement targets invalidate it. Identical refresh requests share pending work or reuse the completed presentation, so the refresh after sync planning does not restart unchanged work. Superseded results cannot update presentation or its cache. Mounted-device snapshot checks use file-stem sets indexed by Podcast rather than searching the subscriptions and file list for each snapshot. This cache affects presentation only; sync planning continues to resolve and validate its own inputs independently.

A limit restricts how many automatic entries participate. Removing an automatic entry records a stable Podcast-and-file-stem exclusion so it does not immediately return, while explicitly adding it again clears that exclusion. The playlist detail applies saved exclusions to cached automatic rows immediately, before background resolution finishes; a failed save leaves the row visible. Deleting a Podcast removes its entries, snapshots, exclusions, and automatic selection from every playlist; when no selected Podcasts remain, automatic additions are disabled and the playlist becomes manual-only.

Earlier development builds briefly exposed All Podcasts, Recently Downloaded, and device-sync-based automatic sources. Their persisted identifiers and download history remain decodable so existing local test data is not lost, but the editor no longer offers those rule types. During sync, the planner resolves explicit entries to planned copies or existing exact/conservative device matches, then independently resolves automatic rules against projected post-sync device files. Planned deletions are excluded, planned copies are included, explicit and automatic results are deduplicated, and unavailable entries are omitted.

Each nonempty playlist is encoded as UTF-8 extended M3U at `[configured playlist directory]/<playlist-name>.m3u`. The configured playlist directory defaults to the Podcast directory for compatibility with existing devices and can be changed per device in Settings beside the Podcast folder, including to a root-level folder such as `playlist_data`. Entries use backslash-separated paths calculated relative to the playlist file's directory, so the same encoding works when playlists and podcast media live in different folders. When none of a playlist's episodes are present or planned for copy, sync removes its SPM-owned M3U from the device but retains the playlist definition in the app; a later sync recreates the file after an episode becomes available.

Before scheduling a write, the planner compares the encoded bytes with the validated, already-owned file in the current playlist directory. An exact match is retained without a write or an update count; missing, changed, or unreadable files still receive a planned write, and unowned collisions still stop planning.

SPM records playlist filenames and the directory written or verified unchanged by a successful sync, preserving ownership for future updates and deletions. Renames, deletions, and emptying leave durable ownership state until a successful sync removes the old file. Ownership never transfers merely because the configured folder changes, so an unrelated same-named playlist in a new folder is not overwritten or removed.

Playlist writes and removals delete only verified AppleDouble sidecars with the exact matching `._<playlist-name>.m3u` name.

## Manual Downloads

The selected Podcast’s sidebar controls offer `Download Multiple Episodes…` between Edit and Remove, following Refresh. The action is disabled until local download state has loaded or when every episode is already downloaded or queued. Its sheet captures the displayed episode order, starts without a selection, and uses a lazy native list with checkboxes, Shift-click ranges, and one Select All checkbox that selects or clears every available episode. Already prepared or queued episodes are labeled and unavailable for selection; Select All covers the full list, including offscreen rows. Selection and confirmation exclude episodes that become prepared or queued while the sheet is open. Cancel discards the selection. The fixed footer confirms the selected count before adding episodes to the existing shared preparation queue. Single and bulk manual downloads share activity acknowledgement, refresh-summary reconciliation, HTTP permission handling, and sync-plan rebuilding. Bulk download does not start device sync or change retention settings.

## Automatic Downloads

Automatic downloads run after startup, full, targeted, and new-subscription refreshes. They prepare files on the Mac but do not start a device sync.

The app stores stable episode IDs as indexed SQLite rows, with current episodes ordered newest first. Existing `automatic-downloads.json` state is imported once and retained for recovery. The first successful refresh for a new, re-enabled, or retargeted subscription records a baseline without downloading older episodes. Later successful refreshes can prepare the latest 1, 2, 3, or all newly observed episodes for each included feed. Episodes outside a numeric limit are recorded as observed so they do not download on a later refresh.

Failed refreshes do not advance the baseline. Failed media downloads remain pending for a later successful refresh, while download history prevents deleted local files from being downloaded again. Turning automatic downloads off clears pending work. Disabled feeds discard their baseline; excluded feeds keep their baseline current.

## Device Detection

Device detection is conservative and explicit.

Detection rules:

- inspect mounted volumes under `/Volumes`
- consider only removable or external volumes
- read optional `[device root]/.spmconfig` for Simple Podcast Manager device settings, including `podcast-dir` and the optional `playlist-dir`
- use the configured `podcast-dir` as the podcast sync target, such as `music` or `podcasts`
- default to `[device root]/music` when `.spmconfig` is absent or does not specify `podcast-dir`
- default the playlist directory to the configured Podcast directory when `.spmconfig` does not specify `playlist-dir`
- require the resolved podcast sync target to exist before selecting the device

Selection behavior:

- if exactly one valid device is present, auto-select it
- if multiple valid devices are present, require user selection
- if no valid device is present, disable sync

Every mutation must pass the safety boundaries below. Uncertain or malformed paths stop the operation.

The app does not require manufacturer-specific identification beyond these rules.

Deleting a Podcast removes its in-memory RSS episodes, summaries, and errors without fetching the remaining feeds. A completed device inventory for the same device and Podcast directory is reduced to the remaining subscriptions and reused for planning; missing, in-progress, or incompatible inventories are refreshed. Retained device files from deleted Podcasts become candidates for an explicit other-audio review, never automatic deletion. Existing other-audio review results and selections are invalidated when ownership changes.

Automatic device refresh inventories only the immediate app-managed directory for each subscription. It does not collect unrelated audio. After that inventory, a constant-memory presence probe walks off the main actor and stops as soon as it finds one supported audio file outside the managed inventory. The resulting managed inventory is reused for episode status and sync-plan rebuilds until the device, configured podcast directory, or subscription set changes. External players can have slow storage, so inventory and planning filesystem reads run outside the main actor, obsolete work is cancelled, and closely spaced device-topology notifications are coalesced.

Device episode status and sync planning prefer the exact filename generated from current RSS metadata. Download history keeps the title at download time and an optional list of other titles seen for the same subscription and episode ID. Older records supply their original title without a migration. Refreshes and repeat downloads retain distinct titles. History alone never creates an episode row.

The managed inventory resolves fallback matches across the podcast's current episodes and retained downloads before playlist or sync filtering. A match requires a managed file in the resolved podcast directory, the same UTC publication day, a current or previous podcast title, and a current or recorded episode title after filename sanitization. Exact matches take precedence and ambiguous candidates remain unmatched. Episode status, sync, retention and playlists reuse the original path. Matching never renames, moves or deletes files.

The `Scan for Other Audio` button appears only when the presence probe finds a candidate. Choosing it opens a dedicated review sheet and starts a cancellable background operation that recursively inventories the configured podcast directory, excludes files from the current managed inventory, and reports progress without blocking the UI. Large result sets render lazily. After explicit per-file selection, the red `Delete Selected` button confirms and immediately deletes only the checked files without an additional popup. The button is disabled when nothing is selected. Deletion errors remain visible inside the review sheet, and failed files remain selected for retry; successful partial deletions are removed from the results. Closing the sheet clears the selection without deleting anything. Disconnecting, changing the configured directory, or refreshing the device invalidates the review.

When the user changes the configured podcast directory, Settings previews every app-managed episode that is currently known in the old directory. The user may move those exact files, leave them in place, or cancel. A confirmed migration preserves the relative per-podcast layout, rejects destination collisions and files without clear app ownership, rolls completed moves back if a later move or the config write fails, then updates `[device root]/.spmconfig`. After success, it removes only source podcast subdirectories proven empty and their matching macOS metadata sidecars; it never removes either podcast-directory root. Existing playlist links are updated in the same migration transaction only for exact filenames recorded as SPM-owned in the current playlist directory. The reviewed original bytes and current ownership are revalidated before any move. A playlist or configuration write failure rolls back both completed playlist updates and media moves. Other audio is never included in a folder migration.

## Sync Layout And Deletion

Managed files live under per-podcast folders:

- `[configured podcast directory]/<podcast-name>/`

This layout makes ownership safer than a flat directory.

Delete behavior:

- never schedule a deletion unless the user selected that file
- optional device cleanup starts disabled and only preselects eligible files for the current Sync review
- rank dated app-managed device episodes and dated planned copies newest-first within each subscription
- preselect only existing device episodes beyond the configured per-podcast limit; keep every episode tied on the retention-boundary publication day
- never automatically select an undated file, unrelated audio, or a file that cannot be associated with a current subscription
- show every proposed cleanup deletion with its own checkbox and rebuild the executable plan after selection changes
- show a clear cleanup or removal notice before starting any plan that contains deletions; retention-cleanup copy names the configured per-podcast limit and points back to Settings
- require an explicit recovery selection before replacing an incomplete device copy, then show both its exact deletion and replacement copy in the reviewed plan
- identify app-managed episodes from their podcast folder and filename metadata
- only delete other audio inside the configured podcast directory after explicit per-file user selection and confirmation
- never bulk-delete by loose pattern matching
- prefer exact planned file URLs over directory-wide operations
- explicit playlist membership excludes an episode from automatic retention cleanup, but never blocks an explicit user-selected deletion
- surface playlist-protected retention candidates separately and leave them unselected by default
- remove playlist membership and record applicable automatic exclusions only after the protected device file is successfully removed

## Audio Conversion

All synced output on the device should be MP3.

- if a downloaded enclosure is already acceptable MP3 output, keep it
- otherwise convert it through `ffmpeg`
- finalize every MP3 with a small, deterministic ID3v2.3 tag using the RSS episode and podcast titles, the configured genre when nonblank (defaulting to `Podcast`), plus prepared cover art when available
- Settings can prefix `TIT2` with the RSS publication date in fixed `MM.dd` format; this applies only to new downloads
- Settings can customize the `TCON` genre written to new downloads or leave it blank to omit the frame
- keep Unicode in ID3 text, including characters such as `ö` and `ß`
- use printable ASCII for device filenames, prefixed with `yyyy.MM.dd` when the publication date is available and suffixed with the podcast title
- use `ffmpeg` only to convert audio; native Swift code handles MP3 metadata consistently afterward
- conversion happens in the app's local media workspace on the Mac before copy-to-device
- `MediaPreparationService` prepares one episode; the UI queue is the sole concurrency owner across requests, starts the next episode whenever a slot is available, and shares in-flight episodes between callers
- external commands drain stdout and stderr while running, and cancellation terminates and reaps the child before completing

RSS metadata is authoritative. Podcast enclosure files may contain missing, stale, or placeholder ID3 tags because podcast apps normally display metadata from the RSS feed. Offline MP3 players cannot access that feed, so Simple Podcast Manager writes the RSS episode title and podcast title into a deterministic ID3v2.3 tag before syncing.

Simple Podcast Manager does not bundle `ffmpeg`. Users who need non-MP3 conversion must install FFmpeg separately and select its executable in Settings. The app should surface missing `ffmpeg`, conversion, and metadata-writing failures clearly. Artwork preparation is best effort: audio preparation should continue without cover art if artwork fetching or image conversion fails.

## Update System

Installed app builds use Sparkle 2 for in-app updates.

Update design:

- the DMG remains the first-install path
- [Release signing](docs/RELEASE_SIGNING.md) requires a Developer ID Application identity and a Keychain notarization profile. The release builder signs Sparkle's helpers, the framework, the app, and the DMG in that order. Apple must accept the DMG and its ticket must be stapled before Sparkle signs the final bytes.
- Release verification validates the ticket and Developer ID signatures, checks Gatekeeper on the DMG and its app, and compares the read-only mounted app with the build. Development builds keep their separate ad hoc signing path.
- installed `.app` bundles expose `Simple Podcast Manager > Check for Updates…`
- Settings reads and writes Sparkle's own automatic-check preference rather than maintaining a parallel app setting
- when automatic checks are enabled, the installed app checks once per launch and shows Sparkle's update window only when a newer version is available
- `SUAllowsAutomaticUpdates` is false so a background check can notify the user but cannot silently download, install, or relaunch the app
- all development runs disable update checks through the same `AppIdentity` policy used for data routing; only explicitly marked distribution bundles outside a checkout can initialize Sparkle
- Sparkle reads an HTTPS appcast from `SUFeedURL`
- Sparkle requires a signed appcast, disallows package installers, and verifies DMG updates with the public EdDSA key in `SUPublicEDKey` before extraction. Sparkle refuses to start if `SURequireSignedFeed` is enabled without `SUVerifyUpdateBeforeExtraction`.
- Sparkle compares the numeric `CFBundleVersion` to determine whether an update is newer
- `CFBundleShortVersionString` is the user-visible version shown in update UI
- `SPMReleaseTag` identifies the matching GitHub release artifact
- release verification checks the final appcast and DMG signatures and byte lengths against the bundled public key. Publish the generated XML byte-for-byte without post-processing.
- the appcast keeps only the current installer and embeds the cumulative `SPARKLE_CHANGELOG.html`
- each changelog section is labeled with its numeric `CFBundleVersion`; Sparkle marks the installed version and the embedded CSS shows newer releases, keeps the installed release as a muted boundary, and hides older releases
- users on an unrecognized older build see the complete retained changelog, which is the safe fallback
- `scripts/generate-sparkle-changelog.py` builds the cumulative HTML from the current `RELEASE_NOTES.md` and committed release-note history, with the newest correction winning when a release note was amended and exact carry-forward bullets retained only under their earliest release

Do not keep a parallel GitHub-release update checker in the app UI. Sparkle owns installed-app update behavior.

## Safety Boundaries

All device mutations pass through `SafetyValidator` and the scoped file services.

- write `.spmconfig` only at `[device root]/.spmconfig`
- write and delete podcast media only inside the configured podcast directory, which defaults to `[device root]/music`
- write and delete SPM-owned playlist files only directly inside the configured playlist directory
- as the sole cross-directory exception, a user-confirmed podcast-folder migration may move only the exact displayed app-managed files between the old and replacement podcast directories on the same validated device; revalidate the complete plan immediately before execution, roll back on failure, and remove only source podcast subdirectories proven empty plus their matching metadata sidecars
- delete files only after explicit selection in the current plan review; retention cleanup may preselect only proven app-managed files and must allow per-file opt-out
- keep the plan shown to the user identical to the plan passed to the executor
- validate every action again immediately before execution
- other audio requires explicit per-file selection in its review sheet, followed by confirmation through the red `Delete Selected` button
- never touch the Mac's Trash, sibling device folders, or other files at the device root
- refuse the mutation when a path cannot be proven safe
