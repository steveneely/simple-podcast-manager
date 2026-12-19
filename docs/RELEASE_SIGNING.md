# Signing and notarizing releases

These instructions cover direct distribution with a Developer ID Application certificate. They apply to future releases. Previously published installers are unchanged.

## One-time setup on the release Mac

1. After enrollment is active, use Xcode to create or import a [Developer ID Application certificate](https://developer.apple.com/help/account/certificates/create-developer-id-certificates/) with its private key. Select the paid team. Keep an encrypted backup of the identity outside the repository.
2. Run `security find-identity -v -p codesigning`. Set `DEVELOPER_ID_APPLICATION` to the full quoted name for the intended team, including the team ID. The example values below are placeholders.
3. Create a named [notarytool Keychain profile](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow) for that same team. Enter the app-specific password only at the secure prompt. Keep credentials out of shell history, project files, and chat.

```zsh
export DEVELOPER_ID_APPLICATION='Developer ID Application: Example Name (ABCDE12345)'
export NOTARY_PROFILE='spm-notary'
xcrun notarytool store-credentials "$NOTARY_PROFILE" --apple-id 'account@example.org' --team-id 'ABCDE12345'
```

In a new release shell, repeat only the two exports with the actual names. Keep the existing Sparkle signing key and public key unchanged. Apple signing and Sparkle update signing are separate.

## Checks before building

From the checkout root, run the offline signing tests and the Sparkle tests. The latter require resolved SwiftPM artifacts and use a disposable Sparkle key.

```zsh
./scripts/test-release-signing.sh
./scripts/test-verify-update.sh
```

With the identity and profile configured, run `./scripts/release-signing.sh preflight`. This queries Apple's submission history to validate access without uploading a build. The release builder repeats the check before replacing any previous artifacts. Local development uses the existing isolated development workflow and needs neither credential.

## Authorized release or private rehearsal

Follow the [release checklist](../AGENTS.md#publish-checklist). A private rehearsal uses a separate checkout with complete history and stops after verification. The build uploads the signed DMG to Apple's notary service even during a rehearsal. Neither script publishes to GitHub or Pages.

```zsh
./scripts/swift-test.sh
./scripts/build-release.sh
./scripts/verify-release.sh
```

The builder signs [Sparkle's embedded helpers](https://sparkle-project.org/documentation/sandboxing/), the framework and app with hardened runtime and secure timestamps. It signs the compressed DMG, waits for Apple's acceptance, staples and validates the ticket, and checks Gatekeeper. Sparkle then signs the final versioned DMG and appcast. Any subsequent change to the installer requires regenerating the signed update.

Verification requires the same `DEVELOPER_ID_APPLICATION` name. It compares both DMGs, verifies the Developer ID team and ticket, mounts the versioned DMG read-only, checks its app against the build, and assesses Gatekeeper without launching the app. Existing license, Sparkle startup, signature and changelog checks still apply.

## If a check fails

Stop before publishing. If Apple rejects a submission, use its printed submission ID to retrieve the log locally.

```zsh
xcrun notarytool log '<submission-id>' --keychain-profile "$NOTARY_PROFILE"
```

If submission was interrupted, use `xcrun notarytool history --keychain-profile "$NOTARY_PROFILE"` to locate the ID. Resolve any reported signing, entitlement, timestamp or ticket errors and repeat the build and verification. Never reuse an older appcast or upload an intermediate DMG after a failed build.
