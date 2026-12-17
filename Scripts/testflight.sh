#!/bin/bash
set -euo pipefail
umask 077
[[ "$GITHUB_EVENT_NAME" == workflow_dispatch && "$GITHUB_REF" == refs/heads/main ]] || exit 1
for name in APPLE_TEAM_ID ASC_ISSUER_ID ASC_KEY_ID ASC_KEY_P8; do
  if [[ -z "${!name:-}" ]]; then echo "::error::Missing $name"; exit 1; fi
done
[[ "$APPLE_TEAM_ID" =~ ^[A-Z0-9]{10}$ && "$ASC_KEY_ID" =~ ^[A-Z0-9]{10}$ && "$ASC_ISSUER_ID" =~ ^[a-fA-F0-9-]{36}$ ]] || {
  echo "::error::Check team, key and issuer ID formats"; exit 1;
}
private=$(mktemp -d "$RUNNER_TEMP/route.XXXXXXXX")
trap 'rm -rf "$private"' EXIT
key="$private/AuthKey_$ASC_KEY_ID.p8"
if [[ "$ASC_KEY_P8" == *"BEGIN PRIVATE KEY"* ]]; then
  printf '%b\n' "$ASC_KEY_P8" > "$key"
else
  printf '%s' "$ASC_KEY_P8" | /usr/bin/base64 -D > "$key"
fi
unset ASC_KEY_P8
openssl pkey -in "$key" -noout -passin pass: >/dev/null 2>&1 || {
  echo "::error::Invalid ASC_KEY_P8. Use the original Apple PEM or its base64 encoding."; exit 1;
}
python3 Scripts/signing-check.py "$key"
diagnose() {
  # Emit fixed messages only. Xcode logs contain account details.
  local log="$1"
  # Redacted error lines only: quoted text, emails, IDs and paths are removed.
  grep -E 'error:|error\b' "$log" | grep -viE 'warning' | head -12 \
    | sed -E 's/"[^"]*"/"…"/g; s/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+/[email]/g; s/\b[A-Z0-9]{10}\b/[id]/g; s#/[^ ]*/#…/#g' \
    | sed 's/^/  > /' || true
  if grep -Eiq 'no devices|no registered devices' "$log"; then
    echo "::error::Development provisioning requires a registered device"
  elif grep -Eiq 'maximum number|certificate limit|already has a current' "$log"; then
    echo "::error::Signing certificate quota reached"
  elif grep -Eiq 'not authorized|permission|forbidden|access denied|insufficient' "$log"; then
    echo "::error::Signing access denied by Apple"
  elif grep -Eiq 'agreement|license' "$log"; then
    echo "::error::Check pending Apple agreements"
  elif grep -Eiq 'authentication|unauthorized|invalid token' "$log"; then
    echo "::error::Xcode authentication failed"
  elif grep -Eiq 'no signing certificate|private key|certificate' "$log"; then
    echo "::error::Signing certificate unavailable"
  elif grep -Eiq 'no profiles|provisioning profile' "$log"; then
    echo "::error::Provisioning profile unavailable"
  elif grep -Eiq 'bundle version|CFBundleVersion' "$log"; then
    echo "::error::Bundle version rejected"
  else
    echo "::error::Unclassified Xcode failure"
  fi
}
auth=(-allowProvisioningUpdates -authenticationKeyPath "$key" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")
archive="$private/Route.xcarchive"
build="$GITHUB_RUN_NUMBER.$GITHUB_RUN_ATTEMPT"
# An ephemeral runner cannot reuse a development private key. Do not
# provision at archive time. Let Xcode cloud-sign at distribution export.
echo "Archiving unsigned build $build"
if ! xcodebuild -project ProjectRoute.xcodeproj -scheme ProjectRoute -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$archive" CODE_SIGNING_ALLOWED=NO \
  DEVELOPMENT_TEAM="$APPLE_TEAM_ID" CURRENT_PROJECT_VERSION="$build" archive > "$private/archive.log" 2>&1; then
  echo "Stage: archive"
  diagnose "$private/archive.log"
  exit 1
fi
app="$archive/Products/Applications/ProjectRoute.app"
[[ $(plutil -extract CFBundleIdentifier raw "$app/Info.plist") == com.theuncubicle.projectroute ]]
[[ $(plutil -extract CFBundleVersion raw "$app/Info.plist") == "$build" ]]
# The archive is unsigned. Ad-hoc sign embedded frameworks (Google Mobile Ads, UMP) and the app
# so Apple's cloud signing can re-sign them at export (same approach as the ORBIT pipeline).
if [[ -d "$app/Frameworks" ]]; then
  find "$app/Frameworks" -maxdepth 1 \( -name "*.framework" -o -name "*.dylib" \) -exec codesign --force --sign - {} \;
fi
codesign --force --sign - "$app"
internal_only=true
if [[ "${EXTERNAL:-false}" == true ]]; then internal_only=false; fi
destination=export
if [[ "$UPLOAD" == true ]]; then destination=upload; fi
cat > "$private/options.plist" <<PLIST
<plist version="1.0"><dict>
<key>method</key><string>app-store-connect</string>
<key>destination</key><string>$destination</string>
<key>teamID</key><string>$APPLE_TEAM_ID</string>
<key>signingStyle</key><string>automatic</string>
<key>testFlightInternalTestingOnly</key><$internal_only/>
<key>manageAppVersionAndBuildNumber</key><false/>
</dict></plist>
PLIST
if ! xcodebuild -exportArchive -archivePath "$archive" -exportOptionsPlist "$private/options.plist" \
  -exportPath "$private/export" "${auth[@]}" > "$private/export.log" 2>&1; then
  echo "Stage: export"
  diagnose "$private/export.log"
  exit 1
fi
if [[ "$destination" == export ]]; then
  # Verify the actual exported app, not the unsigned archive.
  shopt -s nullglob
  packages=("$private/export/"*.ipa)
  [[ ${#packages[@]} == 1 ]] || { echo "::error::Expected one exported IPA"; exit 1; }
  ditto -x -k "${packages[0]}" "$private/check"
  signed="$private/check/Payload/ProjectRoute.app"
  codesign --verify --deep --strict "$signed"
  codesign -dv --verbose=4 "$signed" > "$private/identity" 2>&1
  grep -Fqx "TeamIdentifier=$APPLE_TEAM_ID" "$private/identity"
  grep -Eq '^Authority=(Apple Distribution|iPhone Distribution):' "$private/identity"
  [[ $(plutil -extract CFBundleIdentifier raw "$signed/Info.plist") == com.theuncubicle.projectroute ]]
  [[ $(plutil -extract CFBundleVersion raw "$signed/Info.plist") == "$build" ]]
  echo "Verified distribution signature, team, bundle identifier and build number."
fi
echo "Build $build completed ($destination, internal only: $internal_only)."
