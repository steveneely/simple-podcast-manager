# AGENTS

## Project Goal

Simple Podcast Manager should feel extremely simple:

plug in device, click sync, done

## Engineering Standards

Code should be:

- clear and readable, with descriptive names and explicit control flow
- simple to change and maintain
- divided into small, focused components with clear responsibilities
- reusable where behavior is genuinely shared, without premature abstraction
- testable through explicit inputs, outputs, and dependency boundaries
- consistent with established project patterns
- covered by focused tests, especially around sync and device safety

Remove duplication when doing so improves clarity. Do not apply DRY mechanically when a shared abstraction would make the code harder to understand.

## UI, UX, and Terminology Standards

### Approval for UI, UX, and Wording Changes

- Ask Steve before implementing any UI, UX, or user-facing wording change that he has not already explicitly requested or approved. Do not silently include these changes in refactors, bug fixes, cleanup, or other work.
- Proactively suggest improvements when you find them: describe the current experience, show the proposed wording or explain the proposed interaction or layout, and briefly explain why it could be better. Ask whether Steve likes the proposal and wants to use it, then wait for his approval before implementing it.
- Keep approved changes within their agreed scope. Approval to change a layout does not authorize rewriting labels, descriptions, tooltips, or other copy; approval to change wording does not authorize changing appearance or behavior.
- Preserve the existing UI, UX, and wording while a suggestion awaits approval. An explicit request or approval already given in the current conversation is sufficient; do not ask again for the same change.

Keep the app visually and behaviorally consistent. New UI and changes to existing UI must follow these conventions:

- Use `Podcast` for the product and domain concept in user-facing copy, type names, file names, variables, functions, tests, and comments.
- Use `feed` only when referring specifically to an RSS document, RSS URL, parser, network request, or derived feed cache. Use `RSS Feed URL` for field labels and explanatory copy; the compact Add Podcast method selector uses `Feed URL`.
- Use `subscription` only when the relationship or portable subscription data is the subject, such as OPML import/export or a persisted subscription identifier.
- Do not introduce `show` as a synonym for podcast. The verb “show” remains appropriate for actions such as `Show more` or `Show in Finder`.
- Keep device support generic. Never use manufacturer names, device model names, or device-specific operating-system names in documentation, source code, tests, or user-facing UI. Describe the relevant capability, filesystem behavior, or compatibility constraint instead.
- Use buttons for app actions, links only for navigation to a URL, and toggles or checkboxes for selectable on/off state. Do not make a button look like a checkbox or style non-navigation actions as links.
- Make every interactive control recognizable through its native role, label, hover/pressed treatment, selection state, or standard macOS affordance. Icon-only controls must have both help text and an accessibility label.
- Use `HoverIconButton` and `HoverIconMenu` for compact toolbar actions so icon size, hit target, hover feedback, and accessibility stay consistent. Destructive controls should use the shared destructive treatment.
- Prefer text buttons for primary workflow actions. Place dialog actions in a trailing footer with Cancel or Close before the primary action, and use a prominent style only for the primary action when emphasis is needed.
- Use native SwiftUI controls and standard macOS interaction behavior before creating custom interaction styles.
- Keep capitalization, nouns, and action wording consistent across menus, buttons, headings, alerts, tooltips, empty states, and settings.

When changing UI:

- review the affected screen beside related screens for control style, spacing, hierarchy, terminology, and interaction-role consistency
- verify keyboard, hover, disabled, selected, destructive, and accessibility states that apply
- add or update focused UI-facing tests for presentation and state behavior
- inspect the running app when appearance or control semantics changed; use a packaged `.app` when bundle behavior matters

Keep refresh and download feedback responsibilities distinct: the lower-left podcast footer shows library refresh progress and retains the expandable refresh outcome, while the status beside the Device section shows only active media preparation and downloads. In refresh summaries, use blue for still-new state, green for successful downloads, orange for warnings, and neutral text for checked and discovered counts. Avoid duplicating live download progress between the two locations, and do not rely on transient podcast-row badge changes to communicate large-library activity.

Persisted identifiers are a compatibility boundary. Do not rename JSON keys, backup filenames, notification identifiers used externally, database migrations, or SQLite tables merely to match current terminology. Keep the legacy identifier behind a clearly named Swift API and document why it remains, or add and test an explicit migration.

## Critical Safety Rules

These rules override convenience or speed:

- Only write `.spmconfig` at `[device root]/.spmconfig` for app-managed device configuration such as the podcast and playlist target folders
- Only write podcast media under the configured device podcast directory, defaulting to `[device root]/music` when no target is configured
- Only write SPM-managed `.m3u` playlist files directly inside the configured device playlist directory; never overwrite an existing playlist unless its exact filename and directory are recorded as created by SPM for that device
- A user-confirmed podcast-folder migration may move only the exact app-managed podcast files shown to the user from the current configured podcast directory to the selected replacement directory on the same device; validate both directories, reject collisions or uncertain ownership, roll completed moves back if the migration or config write fails, and remove only source podcast subdirectories proven empty plus their matching macOS metadata sidecars
- Only delete app-managed podcast files selected by the user under the configured device podcast directory
- Only delete playlist files whose exact filenames and directory are recorded as created by SPM for that device, plus their matching macOS metadata sidecars
- The app may delete other audio under the configured device podcast directory only when the user explicitly selects and confirms those exact files
- Never touch the Mac's local Trash
- Never modify files outside the mounted external device
- Never modify other device-root files or other folders on the device
- Never delete files the app does not clearly own without explicit, per-file user selection and confirmation
- Preserve the scoped sync cleanup for verified AppleDouble sidecars matching app-managed podcast media. This is a tested compatibility fix for devices that mishandle these files, not general device housekeeping; read [the sidecar investigation](docs/APPLEDOUBLE_SIDECAR_ISSUE.md) before changing it. It does not authorize deleting audio, unrelated `._` files, or device library databases.
- Abort destructive work if path validation is uncertain

If a proposed implementation weakens those guarantees, do not take it.

## Working Conventions

- Follow `ARCHITECTURE.md` for system design and technical boundaries; update it when the design changes
- Prefer simple, explicit implementations and avoid unnecessary dependencies or abstraction layers
- Keep user-visible behavior and executed behavior aligned
- Preserve unrelated user changes in a dirty worktree

When adding files, use the existing package layout:

- `Sources/SimplePodcastManagerCore/`: domain types, persistence, validation, and sync services
- `Sources/SimplePodcastManagerUI/`: SwiftUI screens and view models
- `Tests/SimplePodcastManagerCoreTests/`: core behavior tests
- `Tests/SimplePodcastManagerUITests/`: UI-facing state tests

## Commit Messages

Write commit messages that make the change understandable without opening the diff.

- Use a concise, descriptive subject that states the outcome
- For anything beyond a trivial change, include a short body explaining what changed and why
- Mention important user-visible behavior, compatibility, migration, or safety implications
- Avoid vague or overly compressed messages

## Push and Release Authorization

- Never push code, branches, or tags to a remote without Steve's explicit direction. Requests to investigate, fix, test, or commit changes do not authorize a push.
- Never publish a release or deploy updates to the appcast or website without Steve's explicit direction. A request to push code does not authorize a release or deployment.
- The release and website publishing workflows below describe how to carry out explicitly authorized work; they do not themselves grant permission to push or publish.

## Release Workflow

### Versioning

Before changing release metadata, ask Steve which user-visible semver bump to use unless he already specified it in the current request.

- use a patch bump, such as `1.3.2`, for a small fix, cleanup, copy change, or narrow UX improvement
- use a minor bump, such as `1.4.0`, for a backward-compatible workflow, meaningful capability, or larger sync/download/device behavior change
- use a major bump, such as `2.0.0`, for a breaking change to data compatibility, device behavior, or user workflows

Keep the release identifiers aligned:

- increment the integer `CFBundleVersion`
- update `CFBundleShortVersionString` for every user-facing release
- set `SPMReleaseTag` to the GitHub tag, beginning with `v<CFBundleShortVersionString>`

### Release Notes

Write `RELEASE_NOTES.md` before building, then run `./scripts/generate-sparkle-changelog.py`. The generator combines the current notes with committed release-note history in `SPARKLE_CHANGELOG.html`; the cumulative HTML is embedded in the Sparkle appcast so users who skip releases see every relevant change. Do not edit `SPARKLE_CHANGELOG.html` by hand.

- mention the exact `SPMReleaseTag`
- describe user-visible changes since the previous release
- keep the notes concise, generally 1 to 4 bullets
- omit internal implementation details
- repeat an older change only when it affects compatibility, migration, safety, or requires user action across skipped versions
- never publish generic notes such as only `Build 32.`
- keep the complete git history available when generating the changelog; generation fails when the earliest retained release-note build is missing

### Release Signing and Credentials

Follow the [release signing guide](docs/RELEASE_SIGNING.md) for setup and troubleshooting. Set `DEVELOPER_ID_APPLICATION` to the full Developer ID Application identity and `NOTARY_PROFILE` to the name of a valid notarization Keychain profile for the same team.

Stop before publishing if any signing, notarization, or verification step fails. Never ship an unsigned or ad hoc signed release. Keep ad hoc signing for isolated development builds with `./scripts/build-dev.sh`.

- `SUPublicEDKey` is public and may be committed
- never commit Sparkle private keys, Developer ID credentials, notarization profiles, or appcast signing secrets

### Publish Checklist

Complete every step before calling a release finished:

1. Update the version identifiers and `RELEASE_NOTES.md`, then run `./scripts/generate-sparkle-changelog.py` to refresh `SPARKLE_CHANGELOG.html`.
2. Run `./scripts/swift-test.sh`, `./scripts/test-release-signing.sh`, and `./scripts/test-verify-update.sh`. Run `./scripts/release-signing.sh preflight` to confirm signing and notarization access before building.
3. Run `./scripts/build-release.sh`. The builder must sign the Sparkle helpers, framework, app, and DMG with Developer ID. Require Apple's `Accepted` result and a stapled, validated ticket before Sparkle signs the final DMG and appcast.
4. Run `./scripts/verify-release.sh`. Confirm Gatekeeper accepts both the versioned DMG and the app mounted from it. Verify Sparkle startup and both update signatures without launching the release app.
5. Commit and push the exact source and release metadata used for the build. Rebuild if any tracked release input changes afterward.
6. Create the GitHub release from that commit and upload `dist/updates/SimplePodcastManager-<SPMReleaseTag>.dmg`. The asset name must exactly match the appcast enclosure URL; the generic `dist/SimplePodcastManager.dmg` is not sufficient.
7. Download the public GitHub asset and compare it byte for byte with the verified local versioned DMG. Stop if they differ.
8. Publish the signed, single-release appcast unchanged as `gh-pages:appcast.xml`. Preserve other `gh-pages` files.
9. Verify the live appcast matches the signed XML byte for byte and advertises the new Sparkle version and exact release asset URL. Confirm the live enclosure URL resolves successfully with a HEAD request or equivalent check.

### Website Publishing

- GitHub Pages serves from the `gh-pages` branch at repository root
- keep the canonical website source in `main` at `docs/index.html`
- when changing the website, copy `docs/index.html` to `gh-pages:index.html` and preserve existing `gh-pages` files such as `appcast.xml` and `.nojekyll`

## Testing Expectations

Steve prefers to run the isolated development app himself from this checkout:

```bash
swift run --build-system native "Simple Podcast Manager"
```

Do not build a packaged development app or launch the app unless Steve explicitly asks. Continue running the required automated tests. Leave interactive verification to Steve by default, and report what remains to be checked.

If verification depends on the application bundle, including App Transport Security, Sparkle, `Info.plist`, bundled resources, code signing, or installer behavior, explain why and ask before building or launching a packaged app. Only when explicitly authorized, use:

```bash
./scripts/build-dev.sh
open -n "$PWD/dist/dev/Simple Podcast Manager Dev.app"
```

### Development App Isolation

- Never read, copy, seed from, restore from, write, or use the installed app's database, configuration, downloads, cache, backups, or preferences for development or tests. This includes read-only inspection and visual comparisons using installed data. Use synthetic fixtures or independently created development data only.
- A path inside the checkout is not sufficient proof of isolation. For `swift run`, verify that `AppIdentity` treats the unbundled executable as a development build and resolves its data to `[checkout]/.dev-data/SimplePodcastManager`. For an explicitly authorized packaged launch, verify the dev bundle has `SPMDevelopmentBuild=true`, no `SPMDistributionBuild`, and a checkout-specific `com.steveneely.simple-podcast-manager.dev.*` bundle identifier. Its data must resolve to `[checkout]/.dev-data/SimplePodcastManager`; never `~/Library/Application Support/SimplePodcastManager`.
- Build packaged development apps only with `./scripts/build-dev.sh`. Never launch `dist/build`, `dist/build/dmg-root`, or a mounted release DMG for development, and never use `SKIP_SPARKLE_APPCAST=1 ./scripts/build-release.sh` as a dev packaging shortcut. Release artifact verification must remain static or use isolated development packaging.
- Development apps must disable Sparkle and use their own preference domain. Do not copy production preferences or change system-wide preferences to make a test match.

- Development and verification must use only the app built from this checkout. Never launch, reopen, select, or interact with an installed copy in `/Applications`, `~/Applications`, or any other location outside this checkout.
- When Steve explicitly asks the agent to launch a routine development session, use `swift run --build-system native "Simple Podcast Manager"` from this checkout. When a packaged launch is explicitly authorized, launch only the local `dist/dev/Simple Podcast Manager Dev.app` using its absolute path.
- Never select or launch the app by display name or bundle identifier during development. This includes `open -a`, `cua.getApp("Simple Podcast Manager")`, and bundle-ID lookup: they can resolve to or reopen the installed app even when a development process is running.
- Launch the development app explicitly before selecting it in an automation tool. Never rely on `cua.getApp(...)` or another UI automation lookup to launch or reopen the app, even when passing an absolute path.
- Before attaching UI automation, record the development process PID and verify its executable's absolute path belongs to this checkout. For the packaged build, it must be `[checkout]/dist/dev/Simple Podcast Manager Dev.app/Contents/MacOS/Simple Podcast Manager`.
- For UI automation, select the already-running local packaged `.app` by its absolute path, then verify the running process again before any UI action. A matching window title, app name, or bundle identifier is not sufficient proof. If the tool cannot reliably target that exact development instance, stop UI verification and report the blocker; never fall back to the installed app.
- If the tool cannot target the unbundled `swift run` executable reliably, stop UI automation and leave manual verification to Steve. Do not automatically build or launch a packaged app as a fallback. If Steve explicitly authorizes that fallback, use the local `.app` above and repeat the PID and executable-path checks. Recheck after every relaunch or automation target change. Discard any binding that resolved to an installed copy; do not operate on that copy to recover.
- Quit other development/test copies before launching the local packaged build. Leave an already-running installed app alone; if it prevents reliable targeting of the local build, explain the blocker instead of operating on it.
- After verification, close only the verified development/test instance started for the task and confirm its recorded PID has exited. Do not launch or reopen the installed app as a cleanup step or call an automation lookup that might reopen it after quitting.

### Manual Disk-Image Device Test

Use a disposable FAT disk image to manually test device detection, sync behavior, and device UI without a physical MP3 player. When handing off a device or sync change for manual verification, suggest this workflow to Steve.

Create and mount the test device:

```bash
SPM_TEST_IMAGE=/tmp/SimplePodcastManager-Safety-Test.dmg

hdiutil create \
  -size 512m \
  -fs MS-DOS \
  -volname SPMTEST \
  "$SPM_TEST_IMAGE"

diskutil image attach "$SPM_TEST_IMAGE"
mkdir -p /Volumes/SPMTEST/music
```

The mounted test device is available at `/Volumes/SPMTEST`, with its default podcast directory at `/Volumes/SPMTEST/music`.

After testing, quit the app, detach the test device, and remove the disposable image:

```bash
hdiutil detach /Volumes/SPMTEST
rm -f /tmp/SimplePodcastManager-Safety-Test.dmg
unset SPM_TEST_IMAGE
```

Never substitute a real device or another mounted volume into destructive test commands.

For every behavior change:

- test observable behavior rather than implementation details
- cover the successful path, relevant failure paths, and important boundaries
- add a regression test when fixing a bug
- keep tests deterministic and independent of real devices, network services, clocks, or user data
- use focused fakes and temporary directories instead of broad integration setup when possible
- place domain and service tests in `SimplePodcastManagerCoreTests`; use `SimplePodcastManagerUITests` for view-model and presentation behavior
- run `./scripts/swift-test.sh` before handing off code changes
- never weaken or remove a valid assertion merely to make a test pass

Prioritize coverage where mistakes carry the most risk:

- valid, invalid, and ambiguous device detection
- path validation before every device mutation
- user-visible sync plan parity with executed device actions
- complete-plan capacity math, including space recovered by selected deletions
- config writes touching only `[device root]/.spmconfig`
- app-managed copies and selected deletions touching only the configured device podcast directory
- explicit other-audio deletion requiring per-file selection and confirmation inside the configured device podcast directory
- failed-copy and incomplete-existing-file reporting
- eject only after successful sync

Prefer small, focused tests around planner and safety behavior before broader integration coverage.
