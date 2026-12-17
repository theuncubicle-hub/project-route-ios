# Project Route status

Development branch [route/native-planner](https://github.com/theuncubicle-hub/project-route-ios/pull/1) is a draft. Nothing merged or distributed.

## Milestones and evidence

1. Continued the [successful RouteCore baseline](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/49984110773). The [iOS 17 SwiftUI target and unsigned simulator build passed](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/49984720673).
2. Added directed MapKit estimates, cancellation, throttling, endpoint locks, scalable fallback, confirmed store search, arrival constraints and cold-item controls. [Scheduling CI passed](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/49985267622). Scheduled trips require the time objective and at most 15 stops. No automatic store-hour or closure feed.
3. [Dashboard CI passed](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/49985097405). Map, edits, fuel preferences, original-order savings and Apple Maps handoff are implemented. Live route quality and navigation handoff need device validation.
4. [Voice](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/49985367799) and [optional imports, local suggestions and recalculation controls](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/49985478222) compiled. Voice handles a single destination per confirmation. Routines use repeated approved searches. Proactive changes respond to edits.
5. [Simulator-only test ads and StoreKit build passed](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/49985620989). Production ads, premium entitlements beyond the ad-removal simulation, pricing, stop limits and branding remain undecided. Privacy manifest and accessibility labels added. Consent, VoiceOver, Dynamic Type, StoreKit and permission flows still need interactive verification.
6. Signing and TestFlight blocked. The identifier org.example.ProjectRoute is a placeholder. There is no verified registered identifier or provisioning configuration for this target. No signing credentials were accessed. Linux workspace has no Xcode or attached iPhone. No signing, upload or release attempted.

## Latest verification

[Latest code CI on 9f3d84e](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/49985914411) passed 12 tests with zero failures and both unsigned simulator builds. Subsequent changes are documentation only.

The [reference test build](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/49985723304) passed 11 tests and both simulator builds. The reference test enumerates 48 small route scenarios. Large trips now request at most two itineraries of road estimates, with a 40-stop regression test.

## Next action

Owner action is needed for the registered bundle identifier and matching Apple Developer team and provisioning access. Do not send keys in chat. Next verify signing separately on trusted code, run the [device checklist](VALIDATION.md), resolve any defects and prepare a manually triggered TestFlight build. Public release requires explicit approval. No background development is scheduled.
