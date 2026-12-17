# Project Route

An iOS 17+ SwiftUI route planner and a standalone Swift package. The name and test icon are provisional. The approved bundle identifier is `com.theuncubicle.projectroute`.

## Build

On macOS with Xcode and XcodeGen, run the following from the repository root.

```sh
swift test
xcodegen generate
open ProjectRoute.xcodeproj
```

Run ProjectRoute on an iPhone simulator. The generated project is ignored. Make changes in project.yml. CI uses a standard macOS 15 runner with read-only repository access and signing disabled.

To exercise the optional test configuration, run `xcodegen generate --spec commerce.yml` and reopen the project. Use a Debug iPhone simulator and confirm Commerce/Test.storekit is selected in the Run scheme before buying. Both products use dummy local values. No price or stop entitlement has been set for release. Only the simulator test screen can request a sample ad. Run `xcodegen generate` again to restore the standard project.

## Planning assumptions

- Choose a start, an explicit open or fixed end, then add and confirm stops. Home and Work prompt for an address each time. Edit the input order before locking the first or last position.
- Road estimates are directional and requested serially. Successful results stay in memory for reuse for five minutes. A throttle pauses new requests for a minute. Locking stops can reduce requests. An unlocked 15-stop fixed-end matrix has 240 legs and can take several minutes.
- Through 15 stops, dynamic programming finds the lowest cost in the available matrix. Arrival windows use local time, include waiting and assume zero service time. Only confirmed windows are used. Other estimates do not account for future traffic, closures or changing store hours.
- Larger trips compare the original order and a nearby-first candidate using road estimates, and try a greedy order on the available edges. Incomplete data may miss a feasible route. The heuristic makes no optimality guarantee. Scheduled trips currently require 15 stops or fewer.
- Distance is the mileage of the driving routes returned by Apple. Fuel assumes a constant vehicle MPG and USD per US gallon. Savings subtract planned totals from the original sequence using the same legs, endpoint and assumptions.
- Apple Maps handles individual legs from the device location. After reaching a stop, remove it and refresh the start before planning again. Automatic mode responds to trip edits. There is no continuous background location or traffic monitoring.

See [validation](VALIDATION.md) and [project status](PROJECT_STATUS.md).
