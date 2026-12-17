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
auth=(-allowProvisioningUpdates -authenticationKeyPath "$key" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")
archive="$private/Route.xcarchive"
build="$GITHUB_RUN_NUMBER.$GITHUB_RUN_ATTEMPT"
echo "Archiving build $build"
if ! xcodebuild -project ProjectRoute.xcodeproj -scheme ProjectRoute -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$archive" "${auth[@]}" \
  DEVELOPMENT_TEAM="$APPLE_TEAM_ID" CURRENT_PROJECT_VERSION="$build" archive > "$private/archive.log" 2>&1; then
  echo "::error::Archive failed. Check Apple API permissions, signing certificates and provisioning."
  exit 1
fi
app="$archive/Products/Applications/ProjectRoute.app"
[[ $(plutil -extract CFBundleIdentifier raw "$app/Info.plist") == com.theuncubicle.projectroute ]]
[[ $(plutil -extract CFBundleVersion raw "$app/Info.plist") == "$build" ]]
codesign --verify --strict "$app"
destination=export
if [[ "$UPLOAD" == true ]]; then destination=upload; fi
cat > "$private/options.plist" <<PLIST
<plist version="1.0"><dict>
<key>method</key><string>app-store-connect</string>
<key>destination</key><string>$destination</string>
<key>teamID</key><string>$APPLE_TEAM_ID</string>
<key>signingStyle</key><string>automatic</string>
<key>testFlightInternalTestingOnly</key><true/>
<key>manageAppVersionAndBuildNumber</key><false/>
</dict></plist>
PLIST
if ! xcodebuild -exportArchive -archivePath "$archive" -exportOptionsPlist "$private/options.plist" \
  -exportPath "$private/export" "${auth[@]}" > "$private/export.log" 2>&1; then
  echo "::error::Distribution failed. Check App Store Connect app record, agreements and distribution signing access."
  exit 1
fi
echo "Internal build $build completed ($destination)."
