#!/bin/zsh
# Offline release checks. Only the explicitly listed tools are on the test PATH.
set -euo pipefail
signing=${0:A:h}/release-signing.sh
tmp=$(mktemp -d)
trap '/bin/rm -rf "$tmp"' EXIT
export TMPDIR="$tmp" LOG="$tmp/log" APP="$tmp/Test Podcast.app"
export DEVELOPER_ID_APPLICATION='Developer ID Application: Test (ABCDE12345)'
export NOTARY_PROFILE=fixture
dmg="$tmp/Installer.dmg"
version="$APP/Contents/Frameworks/Sparkle.framework/Versions/B"
mkdir -p "$tmp/bin" "$version/Updater.app" "$version/XPCServices/"{Downloader,Installer}.xpc
touch "$version/Autoupdate" "$dmg"
ln -s B "${version:h}/Current"
ln -s Versions/Current/Updater.app "${version:h:h}/Updater.app"
cp -R "$APP" "$tmp/Matching.app"
cp -R "$APP" "$tmp/Relinked.app"
current="$tmp/Relinked.app/Contents/Frameworks/Sparkle.framework/Versions/Current"
unlink "$current"
ln -s ./B "$current"
cp -R "$APP" "$tmp/Modified.app"
print 'changed' > "$tmp/Modified.app/Contents/Frameworks/Sparkle.framework/Versions/B/Autoupdate"
cp -R "$APP" "$tmp/Other.app"
touch "$tmp/Other.app/Contents/unexpected"
mkdir -p "$tmp/scripts" "$tmp/dist/build"
cp "$signing" "${signing:h}/build-release.sh" "$tmp/scripts/"
touch "$tmp/dist/build/previous"

cat > "$tmp/bin/mock" <<'MOCK'
#!/bin/zsh
set -eu
tool=${0:t}
print -r -- "$tool $*" >> "$LOG"
if [[ -n "${REJECT:-}" && "$tool $*" == *"$REJECT"* ]]; then
  exit 1
fi
case "$tool $1" in
  "security find-identity") print '1) 1234 "Developer ID Application: Test (ABCDE12345)"' ;;
  "codesign --display")
    print "CodeDirectory v=20500 size=42 flags=0x10000(${RUNTIME:-runtime})"
    print "${TIME_FIELD:-Timestamp}=example"
    ;;
  "xcrun notarytool")
    if [[ "$2" == submit ]]; then
      print -r -- "${RESPONSE:-}"
    fi
    ;;
  "hdiutil attach")
    [[ "$2 $3 $4" == "-readonly -nobrowse -mountpoint" ]]
    ln -s "${MOUNTED_APP:-$APP}" "$5/${APP:t}"
    ;;
  "hdiutil detach") unlink "$2/${APP:t}" ;;
esac
MOCK
chmod +x "$tmp/bin/mock"
for tool in xcrun security codesign spctl hdiutil; do
  ln -s mock "$tmp/bin/$tool"
done
for tool in grep plutil mktemp diff rmdir ln unlink; do
  ln -s "$(whence -p "$tool")" "$tmp/bin/$tool"
done
export PATH="$tmp/bin"
export RESPONSE='{"id":"example","status":"Accepted"}'

expect_failure() {
  if "$signing" "$@" > "$tmp/output" 2>&1; then
    print -u2 "Unexpected success: $*"
    exit 1
  fi
}

"$signing" preflight
DEVELOPER_ID_APPLICATION=- expect_failure preflight
DEVELOPER_ID_APPLICATION='Developer ID Application: Other (ABCDE12345)' expect_failure preflight
NOTARY_PROFILE='' expect_failure preflight
REJECT='notarytool history' expect_failure preflight
if DEVELOPER_ID_APPLICATION='' "$tmp/scripts/build-release.sh" > "$tmp/output" 2>&1; then
  print -u2 "Builder accepted an empty signing identity."
  exit 1
fi
grep -q 'Set DEVELOPER_ID_APPLICATION' "$tmp/output"
[[ -f "$tmp/dist/build/previous" ]]

: > "$LOG"
"$signing" sign-app "$APP"
signed=("${(@f)$(grep '^codesign --force' "$LOG")}")
[[ ${#signed} == 6 ]]
expected=(Installer.xpc Downloader.xpc Autoupdate Updater.app Sparkle.framework "${APP:t}")
for i in {1..6}; do
  [[ "$signed[$i]" == *"--options runtime --timestamp"*" /"*"/$expected[$i]" ]]
done
grep -q -- '--preserve-metadata=entitlements .*Downloader.xpc' "$LOG"
grep -q 'subject.OU.*ABCDE12345' "$LOG"
REJECT='Installer.xpc' expect_failure sign-app "$APP"
TIME_FIELD=Signed expect_failure sign-app "$APP"
RUNTIME=adhoc expect_failure sign-app "$APP"

for response in '{"id":"example","status":"Invalid"}' '{"status":"Accepted"}' 'bad data'; do
  : > "$LOG"
  RESPONSE="$response" expect_failure notarize "$dmg"
  if grep -q 'stapler staple' "$LOG"; then
    print -u2 "Stapled a rejected or malformed submission."
    exit 1
  fi
done
REJECT='notarytool submit' expect_failure notarize "$dmg"
REJECT='stapler staple' expect_failure notarize "$dmg"
"$signing" notarize "$dmg"
MOUNTED_APP="$tmp/Matching.app" "$signing" verify "$APP" "$dmg" 2> "$tmp/verify-errors"
if [[ -s "$tmp/verify-errors" ]]; then
  /bin/cat "$tmp/verify-errors" >&2
  exit 1
fi
# B and ./B resolve to the same directory, but the stored link must match exactly.
for fixture in Relinked Modified Other; do
  MOUNTED_APP="$tmp/$fixture.app" expect_failure verify "$APP" "$dmg"
  grep -q 'packaged app differs' "$tmp/output"
done
for failure in 'stapler validate' 'spctl --assess --type open' 'codesign --verify' 'spctl --assess --type execute'; do
  REJECT="$failure" expect_failure verify "$APP" "$dmg"
done
[[ $(grep -c '^hdiutil attach' "$LOG") == $(grep -c '^hdiutil detach' "$LOG") ]]
print "Release signing tests passed."
