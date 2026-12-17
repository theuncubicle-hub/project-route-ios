# Project Route — development instructions

Continue the existing Swift RouteCore package and successful macOS CI; inspect current repository and CI before changing anything. Build a native SwiftUI iPhone app, initially targeting iOS 17+ with availability checks for newer APIs. Owner chose the name TidyRoute (Dec 17, 2026) after "Stopsy" turned out to be reserved by another developer in App Store Connect; an App Store and USPTO search found no conflict for TidyRoute, which is not legal clearance.

## Product
Consumer and professional multi-stop route planning. Core routing first. Use MapKit for search, road travel estimates and maps. Support current or custom start, ask for end (home/work/custom/open), preferred store suggestions with confirmation and alternatives, manual and natural-language voice entry, adding/removing stops mid-trip, time/distance/estimated fuel-cost objectives, locked first/last stops, refrigerated/frozen item prompts, appointment and store-hour constraints when reliable data exists. Show estimated time, miles, fuel and savings versus original order using comparable assumptions. Clearly label estimates and unavailable data. Use Apple Maps handoff for navigation initially; evaluate safe integrated navigation and CarPlay eligibility later. Avoid excessive directions requests; handle throttling, cancellation and unreachable routes. Existing exact optimizer supports 15 stops; use tested scalable heuristics for larger routes.

## Experience and intelligence
Apple-style light/dark UI, prominent microphone, map, upcoming stops, trip metrics and savings details. On-device preferences and routine learning, opt-out and deletion. Optional Calendar and Reminders access. On-device speech/intelligence where supported with deterministic fallback and confirmation. Proactive reoptimization settings: Ask first (default), Automatic, Off; respect constraints and avoid driver distraction. No shopping-list feature in initial release. No mandatory account.

## Monetization
Free with AdMob, no ads during navigation; StoreKit 2 ad removal and premium. Proposed, not finalized: 10 free stops, $4.99 ad removal, $14.99 premium; premium expanded stops, recurring routes, advanced scheduling, multi-day planning, vehicle profiles, history and sharing. Do not finalize prices or limits without approval. Use test ads only until production configuration approved; implement privacy disclosures and consent as applicable.

## Execution
Public repository; no secrets or personal data in code/logs/artifacts. Zero additional spending; standard free GitHub macOS runners only. Build an Xcode project (reproducible generation if needed), simulator CI and unit tests. Use small reviewable commits, validate routing correctness, accessibility and privacy. Continue routine coding and debugging without asking for approval. Do not claim tests passed without results. Do not expose credentials to PR workflows or untrusted code. Existing repository secret names: APPLE_TEAM_ID, ASC_ISSUER_ID, ASC_KEY_ID, ASC_KEY_P8. Values unverified. Configure signing and provisioning separately as needed; trusted manually triggered deployment only, no public App Store release without explicit approval. No paid services or runners. Stop for missing permissions, signing blockers, major product decisions, costs, or public release approval. Task execution limits may also stop work. Do not invent capabilities or guarantee live traffic/closure/store-hours data.

## Milestones
1. Inspect existing package and CI; establish native app target and simulator build.
2. MapKit destination search, travel-cost matrix, route planning and constraints; test.
3. Dashboard, trip editing, preferences and savings.
4. Voice, routines, optional Calendar/Reminders and proactive changes.
5. Test ads, StoreKit, privacy and accessibility.
6. Signing, TestFlight and device validation; prepare release for owner approval.

Two assistants (ChatGPT and Claude) alternate on this repository. Pull first, and record what you changed and what is next in the shared work log in PROJECT_STATUS.md before stopping. Maintain PROJECT_STATUS.md with completed work, current task, verified build links/results, blockers, next steps and whether owner action is needed. Update at each milestone and before task completion. Continue as far as the execution environment permits. Do not claim background work after task ends.
