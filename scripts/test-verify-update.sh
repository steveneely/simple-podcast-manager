#!/bin/zsh
set -euo pipefail
cd "${0:A:h}/.."
signer=.build/artifacts/sparkle/Sparkle/bin/sign_update
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
swiftc scripts/verify-update.swift -o "$tmp/verify"
swift -e 'import CryptoKit
import Foundation
let key = Curve25519.Signing.PrivateKey()
print(key.rawRepresentation.base64EncodedString())
print(key.publicKey.rawRepresentation.base64EncodedString())' > "$tmp/keys"
head -1 "$tmp/keys" > "$tmp/key"
cp Packaging/Info.plist "$tmp/info.plist"
plutil -replace SUPublicEDKey -string "$(tail -1 "$tmp/keys")" "$tmp/info.plist"
plutil -replace SPMReleaseTag -string v1.0.0 "$tmp/info.plist"
plutil -replace CFBundleVersion -string 1 "$tmp/info.plist"
plutil -replace CFBundleShortVersionString -string 1.0.0 "$tmp/info.plist"
printf test > "$tmp/update.dmg"
signature=$("$signer" --ed-key-file "$tmp/key" -p "$tmp/update.dmg")

make_feed() {
  cat > "$tmp/appcast.xml" <<XML
<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" version="2.0">
<channel><item><sparkle:version>1</sparkle:version><sparkle:shortVersionString>1.0.0</sparkle:shortVersionString>
<enclosure url="https://example.org/SimplePodcastManager-v1.0.0.dmg" length="$1" sparkle:edSignature="$signature"/>
</item></channel></rss>
XML
  "$signer" --ed-key-file "$tmp/key" "$tmp/appcast.xml"
}
verify() {
  "$tmp/verify" "$tmp/info.plist" "$tmp/appcast.xml" "$tmp/update.dmg" https://example.org/
}
expect_failure() {
  if verify; then
    echo "Incorrectly accepted $1" >&2
    exit 1
  fi
}
make_feed 4
verify
# Sparkle rejects this configuration at startup even with valid signatures.
cp "$tmp/info.plist" "$tmp/valid.plist"
plutil -remove SUVerifyUpdateBeforeExtraction "$tmp/info.plist"
expect_failure "missing verification before extraction"
plutil -insert SUVerifyUpdateBeforeExtraction -bool false "$tmp/info.plist"
expect_failure "disabled verification before extraction"
cp "$tmp/valid.plist" "$tmp/info.plist"
verify
sed -i '' 's/<item>/<item> /' "$tmp/appcast.xml"
expect_failure "edited XML"
make_feed 5
expect_failure "incorrect enclosure length"
make_feed 4
printf edit > "$tmp/update.dmg"
expect_failure "same-size replacement DMG"
echo "Update verification tests passed."
