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

[TestFlight 5.1](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/49993704982) uploaded with external testing allowed. It was not assigned to any group (it showed Missing Compliance) and the owner chose to wait for the redesign instead.

## Shared work log (ChatGPT and Claude alternate on this repo)

### 2026-12-19 (early morning) — Claude: premium redesign ("Midnight")
**Merged to main on 2026-12-19 with the owner's approval, together with `plan-ahead`. TestFlight upload follows from main.**
Owner approved: Midnight palette with a darker navy and ivory buttons, four tabs (Plan, Trips, Routines, Settings), the ad in its own space on Plan. Mockups: "TidyRoute redesign proposal" in the owner's Claude artifacts.
- `App/Design/Theme.swift` holds every color (light and dark) and the display face. Each color has one job: sea glass/teal = route and links, brass = time at a stop, navy or ivory = main button. Don't use stock blue or `Color.accentColor`.
- `App/Design/Components.swift`: `card()`, `DeepHeader`, `deepBar()`, `page()`, `MainButtonStyle`, `QuietButtonStyle`, `ChoiceBar`, `StopMinutesButton`, `RouteRail`/`RailRow`, `TripDial`, `MiniRoute`, `SheetHeader`.
- Overpass fonts in `App/Fonts` (SIL Open Font License, `OFL.txt` bundled), registered at launch.
- Plan (`HomeView`) now holds the trip itself; `TripEditor` and `StopOptions` are gone. `StopSheet` replaces the stop menu. Manual drag reordering was removed because the optimizer always reorders. Search shows one row per address (`PlaceSearch.onePerAddress`). Choose Location leads with the best three. Voice can go straight to the route.
- Checked in the simulator: light, dark, and accessibility-extra-large text on iPhone 16 Pro, 16e and 17 Pro. Not yet checked on a real iPhone or with VoiceOver.
- `screenshots.yml` inputs: `screens`, `device`, `size`.
- **Build 23.1** uploaded from main ([run 50509578600](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/50509578600), external-eligible). In Owner Testing and Family, both showing Testing in App Store Connect, with What to Test notes.
- Next: tester feedback on 23.1; fix the Final stop name cut off on the When screen at the largest text sizes; App Privacy label.

### 2026-12-19 — Claude: plan ahead (stop times, arrive by, full saved trips)
**Merged to main on 2026-12-19 with the premium redesign.**
- RouteCore: `Schedule` (latest departure, arrivals); `dwell` (seconds per stop) and `deadline` in `Plan`/`FlexibleTrip`. With arrival windows the exact solver runs in reverse (checked against brute force). `estimate.seconds` now includes time at stops when planning for time. `SpokenTiming`/`SpokenClock` read "by 12:45 tomorrow", "leave at 9:30", "for 10 minutes", "a couple minutes at each stop".
- App: `TripTiming` + `TimingSheet` (When on Home and Your Trip, Change on the route); Arrive By pins the chosen final stop last. Usual stop time in Settings (default 5 min), per stop with a minutes button on every stop row (Your Trip, voice review, route), including a typed amount. Directions requests pass `departureDate` for planned trips.
- `SavedTrip` keeps name, times, minutes, windows, locations, pins and objective (optional fields, old saves load). Opening one re-plans it; a passed time moves to the next day it is still ahead.
- Voice times come from the deterministic parser, matched by name to Apple Intelligence stops, and are confirmed on the review screen.
- Privacy policy updated on the branch (planned drive time goes to Apple Maps).
- 46 tests pass ([core-ci 50455823570](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/50455823570)); screenshots 50454577768 and 50455821731 reviewed. `screenshots.yml` takes a `screens` input.
- Not tested on a real iPhone: spoken times through the microphone, saving and reopening a trip, and whether Apple Maps changes drive times for a future departure.
- Next: merge, run TestFlight, add the build to Owner Testing and Family.

### 2026-12-17 (11 pm) — Claude: new TidyRoute icon
- Owner wanted the Stopsy-style icon (route + map arrow) reworked for the TidyRoute name. Drew three T-route options in the same navy #0B2653 / mint #5CEFD6 / white; owner picked **B**: route starts at a white ring under the T, climbs the stem, turns right into a white map arrow, with a left arm completing the T. Centered (bounding box within 1 px of center).
- `App/Assets.xcassets/AppIcon.appiconset/Route.png` replaced (1024×1024, RGB, no alpha); `docs/icon.svg` (support site favicon) updated to match.
- **Build 22.1** (run 50234436589) in Owner Testing and Family (submitted for beta review).

### 2026-12-17 (late night) — Claude: add missed stops in Plan by Voice
- Owner: if voice misses a stop (e.g. "UPS Target" heard as one place), let the user add another stop by hand or by voice after the first pass.
- `VoiceTripSheet`: review screen has **Add More by Voice** (keeps current stops, listens again, appends new ones, skips duplicates; Back returns to the list) and **Add a Stop** (PlaceSearch incl. "Any <brand>"). "Speak Again" became **Start Over**; "What you said" shows every round.
- `PlaceLookup.splitRunTogether`: when the match for a multi-word phrase misses one of its words, tries each split and keeps it only if both halves are real nearby places whose names contain the words (never splits off a kind of place like "donuts"). Same-named places ("City Hall") now resolve to the nearest.
- core-ci 50217445388 passed; screenshots 50215291019 show "UPS Target" → Any UPS + Any Target.
- **Build 21.1** (run 50217922572) added to Owner Testing and Family (submitted for beta review). 20.1 cleared review for Family.

### 2026-12-17 (late) — Claude: TestFlight feedback from Curtis (18.1)
- "Sending me to UPS in California by voice": voice resolved "UPS" to a UPS Access Point in Vallejo, CA (951 mi); MKLocalSearch region is only a hint. Fix: `PlaceLookup.search(_:around:radius:pointsOnly:)` sets `regionPriority = .required` (iOS 18+) and drops results farther than the radius (25 mi for spoken places, 8 km boxes for trip-area chain searches); flexible pools are limited to locations near the trip.
- "Don't say it saves time vs. my order": owner chose to remove it entirely. Removed the savings banner and ComparisonView; solve no longer looks up the user's-order legs (`compareWithOriginal: false`), which also saves lookups.
- core-ci 50211368413 passed. 18.1 cleared beta review and is live for Family. **Build 20.1** (run 50212049602) added to Owner Testing and Family (submitted for beta review).
- Next: App Privacy label; watch for new tester feedback.

### 2026-12-17 (night) — Claude: "then" means straight there
- 17.1 added to Owner Testing. 6.1 cleared Beta Review; **18.1** (same code as 17.1, uploaded external-eligible) added to Family and submitted for beta review.
- Owner test of 17.1: Choose Location listed the right UPS, but the trip routed Dunkin' → UPS → Hobby Lobby → RMCA because the voice rule was "anytime before" (spoken "then"). Fix: `SpokenTrip` "then" links are back-to-back (before/after stay anytime); Apple Intelligence instructions say the same. Rows now read "Sometime before X · stops can come between" vs "Right before X"; menu item renamed "Go Straight There (Back-to-Back)". Test `testThenMeansStraightThere` (34 pass, core-ci 50208689245).
- Uploaded **build 19.1** (run 50209226715), added to Owner Testing with notes.
- Next: add 19.1 to Family once 18.1 clears beta review; App Privacy label.

### 2026-12-17 (evening) — Claude: every chain location + Choose Location
Owner feedback on 16.1: "Any UPS" picked the far-south UPS Store although one sat between Dunkin' and RMCA; no way to pick a different location. Owner chose: best = least total trip time; Choose Location list; search around the whole trip; chains default to best on route.
- Cause: one MKLocalSearch batch per stop; only 3 candidates kept by nearness to fixed stops; drive-time guess (×1.15 at 50 mph) could be slower than real fast roads (Powers Blvd), so good locations were never looked up.
- RouteCore `FlexibleRoute`: `Calibration.bound` (straight line at 70 mph, never slower than real), tightening to 70% of this trip's average speed after 4 real legs; `ranked` (top plans), `shortlist` (keep 4 locations per stop by whole-trip cost at typical speed), `solve` looks up legs of the top 2 plans per round, returns `FlexibleOutcome` (known legs, learned calibration, `estimatedLegs`). Legs Apple Maps can't answer use a typical estimate instead of failing. Tests: fast-road UPS, shortlist, busy Maps (33 pass, core-ci 50184380309).
- App: `PlaceLookup.searchAround` searches the chain near start, every fixed stop and end (16 km boxes), merges, dedupes (200 m). `FlexibleStop` now has query/anyOfType/locked. `RoadService.legs` runs 4 lookups at once (0.25 s spacing, 45/min, retries), returns nil for unanswered legs. `TripStore.locations(for:)`, `refineLocations` (real times for the 6 likeliest), `useLocation`, `useBestLocation`, `estimatedLegs` note on route screen. New `ChooseLocationSheet` (… menu → Choose Location…). Debug `-demoScreen locations`.
- Screenshots 50184909682 reviewed. Merged to main.
- TestFlight run 50187398326 uploaded **build 17.1**. Not yet in Owner Testing: App Store Connect signed out in the browser; owner to sign in (or add it himself).
- Next: add 17.1 to Owner Testing; owner to retest the UPS/Dunkin'/RMCA trip; Family when 6.1 clears review; App Privacy label.

### 2026-12-17 (later) — Claude: flexible stops, back-to-back pairs, objective switch, pause-proof voice
Owner feedback on 15.2: pauses wiped earlier speech; swapping Dunkin' for Starbucks picked one across town; switching Time/Distance/Fuel needed Edit; optimize took ~1 min; wants coffee → RMCA grouped. Owner chose: back-to-back for linked stops, best-fit location on route, "coffee" = any coffee shop, listen until Done.
- RouteCore: `Optimizer`/`Plan` take `directlyAfter: [Int: Int]` (back-to-back). New `FlexibleRoute` (`FlexibleTrip` with candidate nodes per stop; `best` tries every location pick within a work budget; `solve` asks for real drive times only for legs of the current best route, re-solving until the winner uses only real legs, then fetches the user's-order legs for honest savings). New `TranscriptJoiner` keeps speech across recognizer segments. `SpokenTrip.Rule.backToBack`; "grab a coffee" with no shop → "coffee" stop. Tests: FlexibleRouteTests, TranscriptJoinerTests, updated SpokenTripTests (30 pass, core-ci 50146312903).
- App: `RoadService.legs` (shared gate: 1 s spacing, 45/min, retries with backoff, 5-min cache) + `estimate` (straight line ×1.15 at 50 mph); map lines use the same gate. `TripStore.flexible[UUID: FlexibleStop]`, `OrderRule.backToBack` (default true; one partner each way), `toggleBackToBack`, `lockLocation`, `switchObjective` (keeps old route visible, dimmed, with "Re-optimizing…"). `PlaceLookup` resolves spoken/typed places; chains need ≥3 distinct nearby spots, kinds ("coffee") ≥2. PlaceSearch shows "Any <brand> · best one on your route". VoiceInput restarts segments until Done (no time limit in Plan by Voice). FoundationModels output now has kind (specific/brand/anyOfType) and backToBack.
- Screenshots 50150554270 reviewed (route, voice, editor, search). Merged to main.
- TestFlight run 50157625546 uploaded **build 16.1**, added to Owner Testing with What to Test notes.
- Next: owner to test real Apple Intelligence path; Family when 6.1 clears review; App Privacy label.

### 2026-12-17 — Claude: before/after stop rules + Plan by Voice
- **Order rules** ("visit A before B", e.g. pick up coffee before dropping it off). RouteCore: `Optimizer.order`, `Plan.init`, `RouteEdges.requests/nearbyOrder` take `requiredBefore: [Int: Set<Int>]` (matrix index → indices that must come earlier). Held-Karp only enters a stop once its prerequisites are in the visited set; the >15-stop heuristic only picks ready stops; conflicts throw `noRoute`. Tests: `testPickupBeforeDropOff`, `testConflictingRulesHaveNoRoute`, `testLargeRouteRespectsRules`.
- App: `TripStore.rules: [OrderRule]` (by stop UUID) with `addRule/removeRule/wouldConflict` (cycle check), removed with the stop, saved in `SavedTrip.order` as index pairs. Rule changes re-optimize immediately if a route exists. Stop menu: **Go Here Before… / Go Here After… / Remove "A before B"**; rows show "Before X" / "After X" tags. Pins give way to rules.
- **Plan by Voice** (Home mic → `VoiceTripSheet`): speak the whole trip once → `TripUnderstanding` uses Apple's on-device FoundationModels (`@Generable HeardTrip`, iOS 26 + Apple Intelligence) else the deterministic `RouteCore.SpokenTrip.parse` fallback (tests in `SpokenTripTests`). Each stop resolved with MKLocalSearch, nearest to the trip start / device first. Confirm screen: check/uncheck stops, tap to change a location, toggle order rules, then "Add N Stops". Nothing leaves the phone.
- Debug screenshots: `-demoScreen voice` (and editor now shows a rule). CI core-ci 50135066732 passed; screenshots 50132193840 reviewed.
- Merged to main; TestFlight run 50135554830 uploaded **build 15.2**, added to Owner Testing with What to Test notes (Family waits until Apple clears 6.1).
- Next: Family once 6.1 is approved; App Privacy label from GMA/UMP manifests; test Apple Intelligence path on a real iPhone 15 Pro+/16 (simulator lacks it).

Pull before starting. Before stopping, update this section: what changed, what is in progress, and the next step.

### 2026-12-17 (Claude)

- Owner decisions: build the three approved mockup screens (Home, Optimized Route, Route Comparison) with tabs Home, Trips, Routines, Settings. Keep "Project Route" until a name is chosen. Wait for the redesign before sending a build to the Family group.
- Branch `redesign-mockup-screens`: replaced the single list Dashboard with `App/Model/TripStore.swift` (shared @Observable trip state) and `App/Screens/` (HomeView, TripEditor, RouteView, ComparisonView, TabScreens). RouteCore unchanged. Map shows numbered pins and drive lines (one directions request per leg of the chosen order only). Saved trips, routines and settings stay in UserDefaults on device, with Delete All App Data in Settings.
- `INFOPLIST_KEY_ITSAppUsesNonExemptEncryption: NO` added (standard Apple HTTPS only), so uploads skip the manual compliance question. Reassess if a dependency adds encryption.
- Debug-only `DemoTrip` (`-demoScreen home|route|comparison`) and `.github/workflows/screenshots.yml` capture iPhone 16 Pro simulator screens, light and dark.
- TestFlight: Family external group has Aaron Simmerman and Curtis Bonham, 0 builds. Owner Testing internal group has build 4.1.
- AdMob (owner approved banner on Home only, with Google consent message): app "Uncubicle Route Planner" added, app ID `ca-app-pub-8024879537999535~6064975074`, Home Banner unit `ca-app-pub-8024879537999535/7929041886`. No privacy messages exist yet in the AdMob account.

- Simulator screenshots ([run 50002376287](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/50002376287)) matched the mockup in light and dark. Fixed the end pin covering the start pin on round trips. [PR #2](https://github.com/theuncubicle-hub/project-route-ios/pull/2) merged after [CI](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/50004836529) passed.
- [TestFlight 6.1](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/50005346739) uploaded (external allowed). No compliance prompt. Added to Owner Testing (Testing) and Family (Waiting for Beta App Review). Beta review notes and What to Test updated for the new screens.

### 2026-12-17, later (Claude)

- Owner feedback on build 4.1 (12 TestFlight screenshot notes) fixed in [PR #3](https://github.com/theuncubicle-hub/project-route-ios/pull/3), uploaded as [TestFlight build 7.1](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/50085346683) (the owner calls it "6.2"):
  - Search (`App/PlaceSearch.swift`): `MKLocalSearchCompleter` suggestions while typing, recent places (`PlaceBook`), results sorted nearest first with distance, search field and mic pinned at the top, no fake placeholder rows.
  - Start and End share one pop-up (`App/Screens/EndpointPicker.swift`): Current Location (start only), Home, Work (saved once in Settings), search, plus "Back to my start" for the end.
  - Stops (`App/StopOptions.swift` `StopRow`): tap for Go Here First / Go Here Last / Let App Decide / Arrive By / Cold or Frozen Items / Remove. First/Last tags replaced the keep-first/last switches. Manual drag reorder clears pins.
  - Home trip card is a Start / Stops / End checklist. The main button names the next missing step. Route failures show an alert with Try Again (`TripStore.failure`).
  - Start Navigation opens Apple Maps with every stop via `https://maps.apple.com/directions?...&waypoint=...` (iOS 18.4+), else first stop.
  - `StartLocation` keeps waiting through `locationUnknown` with a 20 s timeout and explains failures.
- Privacy policy and support page in `docs/`, served by GitHub Pages from main /docs: https://theuncubicle-hub.github.io/project-route-ios/privacy.html. Business name matches the owner's site (Uncubicle Labs). `app-ads.txt` already exists at https://theuncubicle-hub.github.io/app-ads.txt for the same AdMob publisher.
- AdMob: EU consent message ("Route Planner EU consent", Do not consent button on) and US states message ("Route Planner US states") published for Uncubicle Route Planner with the privacy URL. IDFA explainer not created (no ATT for now).
- Ads in the app (branch `ads-home-banner`): GoogleMobileAds 12.14.0 (+ UMP 3.x) in `project.yml`, `Config/Info.plist` with the real AdMob app ID and Google's SKAdNetwork ID, `App/Ads.swift` (`AdsController` consent at every launch, `HomeBanner` 320x50 on Home only), Privacy Choices button in Settings when required. Debug builds use Google's sample banner unit. No ATT prompt.
- App name research: no App Store app and no USPTO record found for "TidyRoute" or "Errandry". The only USPTO hit for "Stopsy" is a dead 1988 furniture-display mark (class 20). Crowded or taken: Errandly, Loop, NextStop, Stoptimizer, Route Wise, LoopWise. This is not legal clearance.

### 2026-12-17, end of session (Claude)

- [PR #4](https://github.com/theuncubicle-hub/project-route-ios/pull/4) merged: app renamed **Stopsy** (owner's choice); AdMob app renamed Stopsy; consent + Home-only banner (no ATT). Simulator screenshots confirmed the test banner shows on Home only.
- TestFlight uploads of the ads build failed twice at export: Apple rejected the unsigned `GoogleMobileAds` and `UserMessagingPlatform` frameworks inside the archive ("Invalid Signature"). `Scripts/testflight.sh` now prints the stage and redacted Xcode error lines, and ad-hoc signs embedded frameworks and the app before the cloud-signed export (same approach as the ORBIT repo). Run 50105388554 was never started (GitHub macOS capacity); [run 50108642812](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/50108642812) was queued when the session ended. Check its result first.
- App Store Connect signed the owner out mid-session. Builds 7.1 and the ads build are **not yet added** to Owner Testing or Family, and the App Store Connect app name is still "Uncubicle Route Planner".

### 2026-12-17, afternoon (Claude)

- The signing fix worked: [TestFlight build 13.1](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/50113901245) (Stopsy + ads) uploaded. Earlier runs 50105388554 and 50108642812 never started because GitHub had no free macOS runners.
- Build 7.1 is in Owner Testing. Family can't take 7.1 or 13.1 until Beta App Review finishes 6.1, because Apple allows one build of a version in review at a time.
- App Store Connect: "Stopsy" alone is reserved by another developer, so the listing name is **Stopsy: Errand Route Planner**, subtitle "Plan every stop. Save time.", primary category Navigation. The Home Screen name stays Stopsy.
- The Uncubicle Labs site (theuncubicle-hub.github.io) now lists Stopsy with its privacy link.
- App Privacy label not filled yet. Google's data-disclosure page lists coarse location, device ID, advertising data, product interaction, crash data and performance data, but not linked-to-user or tracking. Read the `PrivacyInfo.xcprivacy` files inside the GoogleMobileAds and UMP packages on a macOS runner before answering.

### 2026-12-17, renamed to TidyRoute (Claude)

- "Stopsy" was reserved by another developer in App Store Connect, so the owner switched to **TidyRoute**. App Store Connect name is now TidyRoute (subtitle "Plan every stop. Save time.", category Navigation). AdMob app, display name, Home title, policy pages and the Uncubicle Labs site all say TidyRoute. Build 13.1 (still named Stopsy, with ads) is in Owner Testing; the TidyRoute build is [run 50117434442](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/50117434442), which was queued for a GitHub macOS runner at session end. Check it first, then add that build to Owner Testing, and to Family once 6.1 clears Beta App Review.

### Next steps

1. Add 13.1 to Owner Testing once processed. When 6.1 clears Beta App Review, add 13.1 to Family (owner approved).
2. Name **Stopsy** and **no ATT prompt** are done everywhere (App Store Connect listing name is "Stopsy: Errand Route Planner"). Still to do: update the App Store privacy label for AdMob data (Product Interaction, Advertising Data, Diagnostics, coarse location; Device ID only if ATT is added) and the app name in App Store Connect, AdMob and the policy pages.
2. Production ads: add GoogleMobileAds and UMP to the standard target, banner only on Home, never on route or navigation screens, consent before any request. Blocked on a hosted privacy policy URL for the AdMob GDPR and US state messages (owner action).
3. Device checklist in VALIDATION.md.

### 2026-12-19, final stop and own order (Claude)

- Owner feedback on 23.1: "At my last stop" never asked which stop was last, so the solver finished at the wrong place; he also wanted to drag stops.
- `EndSheet` replaces the end pop-up: pick any stop as the final one, somewhere else, or "Wherever is fastest". `TripStore.endAt`. Removing the final stop asks again.
- `TripStore.ownOrder` ("Best order" / "My order" on Plan): dragging a handle (`ReorderStack`) on Plan or Your route keeps exactly that order. It's sent to the solver as a full `directlyAfter` chain. Saved in `SavedTrip.ownOrder`.
- Voice review always shows where the trip ends and never assumes it; "end at X", "last stop is X" and "finally X" are understood (`SpokenTrip.finalStop`). Order rules from Apple Intelligence are ignored when no ordering word was said (`SpokenTrip.saysOrder`).
- "At a set time" can be marked as the final stop, which then works back to a leave time.
- Names like "Kingpin Bowling Alley" are no longer split into two stops.
- New `UITests/` run in the `screens` job of core-ci: real taps and drags on Plan and Your route.
- "Then finish at X" (owner's 23.1 screenshots) only sets the final stop; it no longer ties X to the stop said before it. "A, B, then C" puts C after both. When the parser and Apple Intelligence hear the same stops, order rules come from the parser.
- Merged to main with the owner's approval. TestFlight run 50526548248 uploaded **build 24.1** (external-eligible). Next: add 24.1 to Family and Owner Testing in App Store Connect (the desktop browser was offline).

### 2026-12-20, before the drive (Claude)

- Owner chose: Apple map data, spoken turns with mute, small free car set plus holiday cars, and this update first. Mockups approved. The in-app drive screen (Update 2) is next and not started.
- `LeaveAlerts`: "Tell me when to leave" on Your route sets local notifications 15 minutes before and at the leave time. Turning it on saves the trip so the alert can reopen it (`TripStore.load(fromAlert:)`). Each recalculation resets the alerts. Keep the delegate on completion handlers: the async version crashes when an alert is tapped.
- `UpcomingEvents`: Plan shows up to 3 events with an address from the next 7 days, after the user taps Show my calendar events. Leave times are measured from Home, else the last known location. Add starts a trip with Arrive by set. Replaces "Pick from today's calendar".
- `AvoidRoads`: tolls and highways per trip or for every new trip, passed to `MKDirections` (checked: ETAs do honor it) and to Apple Maps links (`avoid=`).
- Privacy policy and the in-app summary updated for calendar, notifications and what goes to Apple.
- UI tests cover a calendar event becoming a trip, avoiding highways, and a real alert arriving and opening its trip.

### 2026-12-20, close calls between locations (Claude)

- Owner report: a Starbucks under a mile from his start was passed over for one by the last stop. Cause: no bug in the solver, but no tie-breaker either. Apple Maps put the choices within about a minute of each other.
- Owner chose: ask on a close call. `FlexibleRoute.closeCalls` finds locations within 3 minutes and 1 mile of the pick using real drive times only, and always considers the one nearest the start. `CloseCallSheet` asks once per set of choices; an answer locks the location. Your route shows the runner-up with a Switch button (`TripStore.closeChoices`).
- The shortlist now always keeps the location nearest the start (`always:`), since straight-line ranking could drop it.
- Distance and Fuel say "Shortest location", not "Fastest".
- Merged to main. [TestFlight run 50661102275](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/50661102275) uploaded **build 26.1**; it is in Family and Owner Testing, status Testing. 25.1 was skipped on purpose (26.1 includes it). Next: the in-app drive screen (Update 2).

### 2026-12-20, driving inside TidyRoute (Claude)

- Start navigation now opens `App/Drive/DriveView` instead of Apple Maps (still offered as "Open in Apple Maps instead"). Owner approved the mockups; an ignored reorder offer keeps the order.
- Navigation logic is in RouteCore and tested: `RoadPath` (matching the car to the route), `Maneuver`, `Announcer` (what to say and when), `Speakable`, `OffRoute`. Apple's `MKRoute.Step` is the drive **up to** its turn: the instruction happens at the end of the step. Checked against real routes.
- `DriveSession` runs the drive: reroutes, traffic refresh every 2.5 minutes, better-order check every 5 minutes (offer at 5+ minutes saved, follows the "When a trip changes" setting, never for the user's own order), arrival by itself, countdown at stops. Location stops while parked and when the drive ends.
- Background modes `location` and `audio` are set so directions continue with the screen locked. When In Use permission only.
- MapKit gives no traffic per piece of route, so traffic shows on the map itself, not as colors on the route line.
- Car art is original, rendered to `Assets.xcassets/Cars`. Holiday cars appear by date (`CarStyle.Kind.inSeason`).
- Safety page once per terms version (`AppSettings.driveTerms`); `docs/terms.html` holds Apple's required notice. Not reviewed by a lawyer.
- Debug: `-demoDrive YES` drives the real route with a simulated car; `-demoWrongTurn YES`, `-demoPace`. Screens `drive`, `driveoffer`, `drivestops`.
- Not tested: a real car, CarPlay (needs Apple's entitlement), the voice through car Bluetooth.

- Merged to main with the owner's approval. [TestFlight run 50674341613](https://github.com/theuncubicle-hub/project-route-ios/actions/runs/50674341613) uploaded **build 27.1**, in Family and Owner Testing, status Testing. Waiting on the owner's first real drive.
- Owner, 2026-12-20: Claude may upload passing builds to TestFlight without asking, and adds each one to Owner Testing and Family together. A public App Store release still needs his approval.
- App Privacy label, read from the SDK privacy files (GoogleMobileAds 12.14.0 and UMP): coarse location, device ID, advertising data and product interaction (linked); crash, performance and other diagnostic data (not linked). Device ID is marked as tracking by Google; the app never asks for ATT, so decide this answer with the owner before publishing.
