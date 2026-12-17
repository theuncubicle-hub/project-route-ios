# Validation before distribution

CI runs the Swift package tests and compiles two unsigned simulator configurations. These checks do not launch the app. Record device model, OS, build SHA and pass/fail for the checks below. Use synthetic destinations and omit identifiers, transcripts and personal calendar data from reports.

## Simulator and device checks still required

1. Launch with a clean install. Check light and dark appearance, maximum Dynamic Type, VoiceOver reading order, numbered stops and map alternatives. Confirm address differences are audible for identically named locations.
2. Deny location, microphone, speech, calendar and reminder access independently. Confirm manual planning still works. Re-enable each in Settings and verify permission prompts occur only after the corresponding action.
3. Try a custom start and a current start. Confirm open, home, work and custom endpoints. Compare two alternative branches of a store. Verify cancel does not add a stop. Check first and last locks, reordering and a cold stop followed by another insertion.
4. Check an impossible appointment, an early arrival with a wait and a fixed destination. Compare a known route with its input order and check miles, minutes, gallons and cost. Test missing fuel preferences and an unavailable baseline.
5. Cancel an estimate in flight, edit the route, disconnect networking and retry. Confirm stale results never replace a newer trip. Simulate throttling with a stub instead of deliberately exhausting Apple quotas.
6. Review voice text before search. Test offline recognition fallback, microphone interruption and backgrounding. Import a synthetic location, then cancel. Confirm learning defaults off, suggestions require repeat confirmations, and deletion and opt-out persist after restart.
7. Check Ask first, Automatic and Off after adding or removing a stop. Verify Apple Maps receives the chosen leg. No ad should appear during handoff.
8. In the simulator commerce configuration, confirm no banner request before consent. Verify the Google test designation, both local purchases, cancellation, revocation, restored entitlements and banner removal. Confirm the normal target excludes the ad package.

## Data and release boundaries

Search terms and route points go to Apple Maps when used. Voice recognition requires on-device support. Calendar and reminder locations are read on demand and can become search terms after confirmation. Preferred searches and optional repeated queries may include addresses. Forget the store and turn off routine learning to erase those saved searches. Fuel and replan settings use app defaults. Review device backups and data retention before shipping.

The standard target declares its use of app-specific defaults in PrivacyInfo.xcprivacy. Reassess privacy disclosures, SDK manifests, consent requirements and advertising settings before any production integration. The sample banner consent button is a test control. No production privacy certification is implied.

For distribution, establish the registered app identifier, team, capabilities and provisioning for the standard build. Keep signing outside pull requests and restrict deployment to an owner-trusted manual workflow on reviewed code. Verify TestFlight device behavior before requesting public release approval. Never publish signing material, upload commerce test builds or enable production prices or ads through this workflow.

## Internal distribution

The approved identifier is `com.theuncubicle.projectroute`. Verify it belongs to the intended Apple team and matches the App Store Connect record before uploading. Use the standard project only.

After review and integration into main, open **Actions → Internal TestFlight → Run workflow** on main. Leave upload unchecked for the first run. The archive must stay unsigned on ephemeral runners to avoid consuming a new development certificate per build. Only the App Store Connect export requests automatic provisioning and cloud distribution signing. It can create distribution resources. The export-only run verifies the signature, authority, team, bundle ID and build number on the extracted IPA. It does not publish artifacts. A successful export verifies more than an unsigned archive but does not prove Apple accepted an upload.

For an internal beta, run the same trusted workflow with upload checked. The build number uses the workflow run number and attempt. Check the matching version and build in TestFlight after Apple processing. Internal-only builds cannot be promoted to an App Store release. Resolve any export compliance questions based on the actual build. Do not invite testers or enable external distribution without authorization.

The workflow uses repository secrets APPLE_TEAM_ID, ASC_ISSUER_ID, ASC_KEY_ID and ASC_KEY_P8 only during signing. Supply the original Apple team API key PEM or its base64 encoding. Public pull request CI uses neither these values nor signed artifacts. Never paste secret values in an issue, log or chat.
