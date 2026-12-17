# Project Route status

Development branch [route/native-planner](https://github.com/theuncubicle-hub/project-route-ios/pull/1) is a draft. Nothing merged or distributed.

## Milestones and evidence

1. Continued the [successful RouteCore baseline](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/49984110773). The [iOS 17 SwiftUI target and unsigned simulator build passed](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/49984720673).
2. Added directed MapKit estimates, cancellation, throttling, endpoint locks, scalable fallback, confirmed store search, arrival constraints and cold-item controls. [Scheduling CI passed](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/49985267622). Scheduled trips require the time objective and at most 15 stops. No automatic store-hour or closure feed.
3. [Dashboard CI passed](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/49985097405). Map, edits, fuel preferences, original-order savings and Apple Maps handoff are implemented. Live route quality and navigation handoff need device validation.
4. [Voice](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/49985367799) and [optional imports, local suggestions and recalculation controls](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/49985478222) compiled. Voice handles a single destination per confirmation. Routines use repeated approved searches. Proactive changes respond to edits.
5. [Simulator-only test ads and StoreKit build passed](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/49985620989). Production ads, premium entitlements beyond the ad-removal simulation, pricing, stop limits and branding remain undecided. Privacy manifest and accessibility labels added. Consent, VoiceOver, Dynamic Type, StoreKit and permission flows still need interactive verification.
6. Internal TestFlight preparation underway. Owner approved com.theuncubicle.projectroute and confirmed membership and repository secrets. Added version 0.1.0, a temporary icon, automatic signing configuration and a manual main-only workflow. No signing, upload or release attempted.

## Latest verification

[Release preparation CI on 124ffbf](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/49987758910) passed all 12 tests, both simulator builds and the unsigned Xcode 26 device archive with metadata checks. Workflow lint, non-main and missing-secret rejection, and local mock export, upload and key cleanup passed. Real Apple access remains unverified.

[Previous CI on 9f3d84e](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/49985914411) passed 12 tests with zero failures and both unsigned simulator builds.

The [reference test build](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/49985723304) passed 11 tests and both simulator builds. The reference test enumerates 48 small route scenarios. Large trips now request at most two itineraries of road estimates, with a 40-stop regression test.

## Next action

The shared browser requires an Apple sign-in. Owner action is limited to signing in and completing Apple verification in the shared browser. No credentials in chat. Next check identifier registration and App Store Connect, finish review and integrate the workflow into main, then verify signing before internal upload. The GitHub connector does not expose workflow dispatch. A signed-in GitHub Actions session or a manual dispatch is needed at that stage. Device validation and explicit public release approval remain outstanding.
