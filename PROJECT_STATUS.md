# Project Route status

[PR #1](https://github.com/theuncubicle-hub/project-route-ios/pull/1) merged into main. Internal testing only. No public release.

## Milestones and evidence

1. Continued the [successful RouteCore baseline](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/49984110773). The [iOS 17 SwiftUI target and unsigned simulator build passed](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/49984720673).
2. Added directed MapKit estimates, cancellation, throttling, endpoint locks, scalable fallback, confirmed store search, arrival constraints and cold-item controls. [Scheduling CI passed](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/49985267622). Scheduled trips require the time objective and at most 15 stops. No automatic store-hour or closure feed.
3. [Dashboard CI passed](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/49985097405). Map, edits, fuel preferences, original-order savings and Apple Maps handoff are implemented. Live route quality and navigation handoff need device validation.
4. [Voice](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/49985367799) and [optional imports, local suggestions and recalculation controls](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/49985478222) compiled. Voice handles a single destination per confirmation. Routines use repeated approved searches. Proactive changes respond to edits.
5. [Simulator-only test ads and StoreKit build passed](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/49985620989). Production ads, premium entitlements beyond the ad-removal simulation, pricing, stop limits and branding remain undecided. Privacy manifest and accessibility labels added. Consent, VoiceOver, Dynamic Type, StoreKit and permission flows still need interactive verification.
6. Registered the approved explicit bundle ID com.theuncubicle.projectroute and created the unpublished iOS record Uncubicle Route Planner with limited access. The device display name remains Project Route. No tester invitations or review submission. Distribution signing verified.

## Latest verification

[Main CI](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/49989007877) passed. [Release preparation](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/49987758910) verified 12 tests, both simulator builds and an unsigned device archive.

The first [manual export](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/49989279625) failed at archive. Added a read-only API preflight and fixed diagnostic categories. The [second export](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/49989672694) verified the Apple API key, team prefix, bundle ID and app visibility, then reported a signing certificate quota at archive. Apple Developer listed ten development certificates and one managed distribution certificate. No certificate was revoked. Both runs had upload disabled.

## Signing resolution

[Export 3.1](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/49990804142) passed all 12 tests and verified the exported IPA signature, distribution authority, team, identifier and version. [Main CI](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/49990734605) passed on the same revision. The archive now uses CODE_SIGNING_ALLOWED=NO. Only the distribution export receives provisioning flags. The development certificate count remained unchanged. Preserve the existing certificates.

## Internal beta and next action

[Upload 4.1](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/49991268978) succeeded for version 0.1.0. Apple processed the internal-only build and displayed Ready to Test after the encryption question was answered for the standard build. Reassess encryption if dependencies or implementation change. No testers invited or public submission made.

Next obtain the owner's choice of authorized internal testers, assign the build and run the device checklist in VALIDATION.md. Owner device feedback is required to confirm hardware behavior. No certificate changes are needed.
