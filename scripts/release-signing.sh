#!/bin/zsh
# Shared by the release builder and the independent artifact verifier.
set -euo pipefail
export LC_ALL=C

fail() {
  print -u2 -- "$1"
  exit 1
}

identity=${DEVELOPER_ID_APPLICATION:-}
if [[ ! "$identity" =~ '^Developer ID Application: .+ \(([A-Z0-9]{10})\)$' ]]; then
  fail "Set DEVELOPER_ID_APPLICATION to the full Developer ID Application certificate name, including the team ID."
fi
team_id=$match[1]
# Require Apple's Developer ID intermediate and Application leaf, not just a matching name.
requirement="=anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = \"$team_id\""

preflight() {
  [[ -n "${NOTARY_PROFILE:-}" ]] || fail "Set NOTARY_PROFILE to the name of a notarytool Keychain profile."
  security find-identity -v -p codesigning | grep -F "\"$identity\"" >/dev/null ||
    fail "No matching valid Developer ID Application identity with a private key was found."
  xcrun --find stapler >/dev/null
  xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null
}

verify_signature() {
  local target=$1 details
  codesign --verify --strict --all-architectures -R "$requirement" "$target"
  details=$(codesign --display --verbose=4 "$target" 2>&1)
  grep -q '^Timestamp=' <<< "$details" || fail "Missing secure timestamp on $target"
  if [[ "$target" != *.dmg ]]; then
    grep -Eq '^CodeDirectory .*flags=.*runtime' <<< "$details" || fail "Missing hardened runtime on $target"
  fi
}

# Sparkle's nested code must be signed before sealing its framework and the app.
process_app() {
  local action=$1 app=$2 framework version target
  local -a targets signing_args
  framework="$app/Contents/Frameworks/Sparkle.framework"
  version="$framework/Versions/B"
  targets=(
    "$version/XPCServices/Installer.xpc"
    "$version/XPCServices/Downloader.xpc"
    "$version/Autoupdate"
    "$version/Updater.app"
    "$framework"
    "$app"
  )
  for target in "${targets[@]}"; do
    [[ -e "$target" ]] || fail "Missing release component: $target"
    if [[ "$action" == sign ]]; then
      signing_args=(--force --options runtime --timestamp --sign "$identity")
      if [[ "$target" == */Downloader.xpc ]]; then
        signing_args+=(--preserve-metadata=entitlements)
      fi
      codesign "${signing_args[@]}" "$target"
    fi
    verify_signature "$target"
  done
  codesign --verify --deep --strict --all-architectures "$app"
}

notarize_dmg() {
  local dmg=$1 response submission_id result
  : "${NOTARY_PROFILE:?Missing notarytool Keychain profile}"
  codesign --force --timestamp --sign "$identity" "$dmg"
  verify_signature "$dmg"
  response=$(xcrun notarytool submit "$dmg" --keychain-profile "$NOTARY_PROFILE" --wait --output-format json)
  submission_id=$(plutil -extract id raw - <<< "$response")
  result=$(plutil -extract status raw - <<< "$response")
  print -- "Notarization $submission_id: $result"
  [[ -n "$submission_id" && "$result" == Accepted ]] ||
    fail "Notarization was not accepted. Inspect the submission with xcrun notarytool log before retrying."
  xcrun stapler staple "$dmg"
  verify_dmg "$dmg"
}

verify_dmg() {
  verify_signature "$1"
  xcrun stapler validate "$1"
  spctl --assess --type open --context context:primary-signature --verbose=2 "$1"
}

case "${1:-}" in
  preflight) preflight ;;
  sign-app) process_app sign "$2" ;;
  notarize) notarize_dmg "$2" ;;
  verify)
    # Assess the actual download, including the copy of the app in the image.
    verify_dmg "$3"
    mount_dir=$(mktemp -d)
    if ! hdiutil attach -readonly -nobrowse -mountpoint "$mount_dir" "$3" -quiet; then
      rmdir "$mount_dir"
      fail "Could not mount the release DMG read-only."
    fi
    trap 'hdiutil detach "$mount_dir" -quiet && rmdir "$mount_dir"' EXIT
    mounted_app="$mount_dir/${2:t}"
    process_app verify "$mounted_app"
    # Compare Sparkle's links themselves without revisiting Versions/B through each alias.
    diff -qr --no-dereference "$2" "$mounted_app" || fail "The packaged app differs from the verified build."
    spctl --assess --type execute --verbose=2 "$mounted_app"
    ;;
  *) fail "Expected preflight, sign-app, notarize or verify." ;;
esac
