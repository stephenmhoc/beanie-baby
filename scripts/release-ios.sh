#!/usr/bin/env bash
# Builds Beanie Baby and uploads it to TestFlight. Modelled on Bureau's script of the same name.
#
#   scripts/release-ios.sh check       only the checks: the API key, and that Apple accepts it
#   scripts/release-ios.sh build       sign and archive, and check the result, uploading nothing
#   scripts/release-ios.sh upload      the same, then upload it
#
# One-time setup is in README.md. Settings:
#   ~/.appstoreconnect/appstore.env    ASC_KEY_ID and ASC_ISSUER_ID, one per line, for every app; or set them in the environment
#   ASC_KEY_PATH                       the key's .p8 (~/.appstoreconnect/private_keys/AuthKey_<ASC_KEY_ID>.p8)
#   BEANIE_BUILD_NUMBER                CFBundleVersion (default: the commit count of HEAD); each upload needs a new one
#
# Xcode signs with the API key: it registers the App ID with push and iCloud, and makes the certificate and profile.
# The key is read from its file and never printed.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT=$PWD

readonly TEAM=8G4H6268W7 APP_ID=com.merimerimeri.BeanieBaby CLOUD=iCloud.com.merimerimeri.BeanieBaby

die() { echo "release-ios: $*" >&2; exit 1; }
step() { printf '\n==> %s\n' "$*"; }
errors() { grep -E "error:|ERROR" "$1" | sort -u | head -20 >&2 || true; }

SETTINGS=$HOME/.appstoreconnect/appstore.env
[[ ! -f $SETTINGS ]] || { set -a; . "$SETTINGS"; set +a; }

check() {
  [[ ${ASC_KEY_ID:-} =~ ^[A-Z0-9]{8,14}$ ]] || die "ASC_KEY_ID isn't set in $SETTINGS (README.md, Releasing)"
  [[ ${ASC_ISSUER_ID:-} =~ ^[0-9a-fA-F-]{36}$ ]] || die "ASC_ISSUER_ID isn't set in $SETTINGS (README.md, Releasing)"
  KEY=${ASC_KEY_PATH:-$HOME/.appstoreconnect/private_keys/AuthKey_$ASC_KEY_ID.p8}
  [[ $KEY == /* && -f $KEY ]] || die "the API key isn't at $KEY, which must be a full path (README.md, Releasing)"
  AUTH=(-allowProvisioningUpdates -authenticationKeyPath "$KEY" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")
  # notarytool only asks who the key is; nothing is submitted.
  local answer
  answer=$(xcrun notarytool history --key "$KEY" --key-id "$ASC_KEY_ID" --issuer "$ASC_ISSUER_ID" --output-format json 2>&1 >/dev/null) ||
    die "couldn't check the API key with Apple: ${answer:-no reason given}"
  echo "the API key works"
}

build() {
  # First: the project is generated, and what's uploaded must be what's committed.
  xcodegen generate >/dev/null
  [[ -z $(git status --porcelain) ]] || die "uncommitted changes; commit them first"
  [[ $(git branch --show-current) == main ]] || [[ -n ${BEANIE_BUILD_NUMBER:-} ]] ||
    die "build numbers count main's commits; switch to main, or set BEANIE_BUILD_NUMBER"
  BUILD=${BEANIE_BUILD_NUMBER:-$(git rev-list --count HEAD)}
  mkdir -p "$ROOT/build"
  OUT=$(mktemp -d "$ROOT/build/release-$BUILD.XXXXXX")
  ARCHIVE=$OUT/Beanie.xcarchive

  step "Archiving build $BUILD"
  xcodebuild archive -project Beanie.xcodeproj -scheme Beanie -configuration Release -destination 'generic/platform=iOS' \
    -archivePath "$ARCHIVE" -derivedDataPath build/ios-release "${AUTH[@]}" CURRENT_PROJECT_VERSION="$BUILD" > "$OUT/archive.log" 2>&1 ||
    { errors "$OUT/archive.log"; die "archiving failed; see $OUT/archive.log"; }

  step "Signing it for TestFlight"
  export_as export || { errors "$OUT/export.log"; die "signing failed; see $OUT/export.log"; }
  ditto -x -k "$OUT/export/Beanie.ipa" "$OUT/ipa"

  # What would only show up on a phone: without these, entries never reach the other parent.
  local app=$OUT/ipa/Payload/Beanie.app signed
  [[ $(plutil -extract CFBundleIdentifier raw "$app/Info.plist") == "$APP_ID" ]] || die "archived the wrong app"
  [[ $(plutil -extract CKSharingSupported raw "$app/Info.plist") == true ]] || die "invite links wouldn't open the app"
  signed=$(codesign -d --entitlements - --xml "$app" 2>/dev/null | plutil -convert json -r -o - -)
  [[ $signed == *"$CLOUD"* ]] || die "the app isn't signed for the iCloud container $CLOUD"
  [[ $signed == *'"InProcessOneTimeLinks"'* ]] || die "the app isn't signed for one-time invite links, and sending one would crash it"
  [[ $signed == *'"aps-environment" : "production"'* ]] || die "the app isn't signed for push notifications"
  [[ $signed == *'"com.apple.developer.icloud-container-environment" : "Production"'* ]] || die "the app isn't signed for iCloud's Production environment"
  [[ $signed == *'"com.apple.developer.ubiquity-kvstore-identifier" : "'$TEAM.$APP_ID'"'* ]] || die "the app isn't signed for the settings it keeps in iCloud"
  local widgets=$app/PlugIns/BeanieWidgets.appex
  [[ $signed == *group.$APP_ID* && $(codesign -d --entitlements - --xml "$widgets" 2>/dev/null | plutil -convert json -r -o - -) == *group.$APP_ID* ]] ||
    die "the app and its widgets aren't signed for the group they share"
  echo "archived and signed: $(plutil -extract CFBundleShortVersionString raw "$app/Info.plist") ($BUILD)"
}

# Signs the archive for TestFlight and leaves it here (`export`), or uploads it (`upload`).
export_as() {
  cat > "$OUT/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>$1</string>
  <key>teamID</key><string>$TEAM</string>
  <key>signingStyle</key><string>automatic</string>
  <key>iCloudContainerEnvironment</key><string>Production</string>
  <key>manageAppVersionAndBuildNumber</key><false/>
</dict></plist>
PLIST
  xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportOptionsPlist "$OUT/ExportOptions.plist" -exportPath "$OUT/$1" \
    "${AUTH[@]}" > "$OUT/$1.log" 2>&1
}

upload() {
  step "Uploading to TestFlight"
  export_as upload || { errors "$OUT/upload.log"
    die "the upload failed; see $OUT/upload.log. If it says the app wasn't found, make its record in App Store Connect (README.md, Releasing)"; }
  echo "uploaded. Apple takes a few minutes to process it; then TestFlight offers it."
}

case ${1:-} in
  check) check ;;
  build) check; build ;;
  upload) check; build; upload ;;
  *) sed -n '2,6p' "$0"; exit 1 ;;
esac
