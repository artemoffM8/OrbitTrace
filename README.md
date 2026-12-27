# OrbitTrace

[ORBIT Observatory](https://github.com/artemoffM8/ORBIT-Observatory) uses OrbitTrace to identify satellites from tracks drawn across the sky.

Supply the observing site, approximate midpoint time and a sequence of azimuth and elevation angles in travel order. An optional estimate of the pass duration can help separate similar tracks.

**Swift package for macOS 14+ · Offline · Swift and C++17**

[What happens when the right satellite is missing?](Docs/Evaluation.md) · [Changes in 1.0](CHANGELOG.md)

## Installation

For a tagged 1.x release, add OrbitTrace to the `dependencies` array in your `Package.swift`.

```swift
.package(url: "https://github.com/artemoffM8/OrbitTrace.git", from: "1.0.0")
```

To track the development branch instead, use

```swift
.package(url: "https://github.com/artemoffM8/OrbitTrace.git", branch: "main")
```

Add `.product(name: "OrbitTrace", package: "OrbitTrace")` to your target’s dependencies, then `import OrbitTrace` in Swift.

## Try it

Both `./check.sh` and `swift test` require the full **Xcode** app. The standalone Command Line Tools do not include XCTest. In Xcode, select your installed version under **Settings → Locations → Command Line Tools**.

Run the check from the package root.

```sh
./check.sh
```

The script runs the public API tests and the release benchmark. A failing test or a missing or changed result vector fails the check. A search p95 above 1 ms prints a warning so slower hosts can still verify correctness.

To run the two parts individually, use

```sh
swift test
swift run -c release trace-bench
```

The [macOS workflow](.github/workflows/ci.yml) runs the same check for pull requests, pushes to main and version tags. Both commands use bundled, fixed catalog snapshots. No account, network access or Python installation is needed.

## Results on simulated lines

**These lines are simulated. The results do not measure accuracy on real observations.** FirstLight uses the same orbital model to generate and rank paths. The second sample uses Skyfield to generate inputs on a disjoint fleet.

The FirstLight snapshot contains 1,536 objects. At Chamonix the planner found 10,148 above-horizon arcs, including 1,797 with an optical window. The benchmark selected 1,295 eligible passes and sampled each at eleven unevenly spaced times over 100 seconds. It added deterministic angular offsets and alternated the midpoint error between −37 and +37 seconds. The search tolerance was 120 seconds. The timed search received an estimate of 90 seconds.

| Measurement | Result |
| --- | ---: |
| Simulated lines | 1,295 |
| Correct first choice without a duration | 1,264 |
| Correct first choice with a duration | 1,267 |
| Strong matches with a duration | 599 |
| Wrong strong matches with the target present | 0 |
| Ambiguous matches with a duration | 294 |
| Strong matches after removing the target | **12** |
| Search latency, p95 | 0.559 ms |

The last accuracy experiment removes the true target from each search. All 12 strong matches in that experiment are false positives. A strong match is a decision rule. It has no calibrated probability.

The latency measurement covers a timed `TraceMatcher.search` call across all optical passes, once per line, in a release build on an arm64 Mac running macOS 27.3.1 with Swift 6.4.4. It excludes catalog loading, propagation, pass planning and line generation. The benchmark prints its counters and the measured p95 on every run.

### Independent sample and timing evidence

On 822 frozen Skyfield strokes from Wellington and Berlin, the correct satellite ranked first **815** times. All **376** strong answers were correct with the target present. Removing the target produced **5** false strong matches. A separate start timestamp accurate to ±2 seconds reduced that count to **1**. On FirstLight the same check reduced **12** to **8**. Both samples retained all original correct strong answers.

The remaining FirstLight errors involve a docked pair and a close formation. A timestamp alone cannot resolve them. [See the twelve cases, limitations and reproduction steps](Docs/Evaluation.md).

## Use the library

Add the local package to an Xcode project and link the `OrbitTrace` product. Supply a local CelesTrak GP JSON file. The example uses a public observing site. Each `SkyMark` stores azimuth clockwise from north and altitude above the horizon, both in degrees.

```swift
import Foundation
import OrbitTrace

func candidates(
  catalog: URL, midpoint: Date, stroke: [SkyMark], elapsedSeconds: Int? = nil
) throws -> [Int32] {
  let fleet = try Vehicle.load(from: catalog)
  guard let origin = fleet.first?.dynamics.origin else { return [] }
  let site = Station("Chamonix", 45.924, 6.870, 1035, "Europe/Paris")
  let mask = Skyline()
  let passes = Planner.tracks(fleet, site).map { Overflight($0, mask) }
  let tick = Int((midpoint.timeIntervalSince1970 - origin).rounded())
  let result = TraceMatcher.search(
    stroke, at: tick, tolerance: 120, passes: passes, observed: elapsedSeconds
  )
  return result.hits.map { fleet[$0.id].id }
}
```

For repeated searches, reuse the fleet and passes. Keep the fleet order unchanged. A `TraceHit.id` is a fleet index and a `Vehicle.id` is a NORAD catalog number. The midpoint must fall inside the fleet’s 24-hour window. Inspect `result.status`, `result.strong` and the score gap before presenting a leading candidate.

### Keep uncertainty when filtering

When a UI hides some objects, search the broadest available fleet first. Filtering a result prevents a hidden alternative from creating a new strong identification. If a direction was recorded with its own clock, use it to reject timing conflicts.

```swift
func displayedResult(
  _ result: TraceResult, visible: Set<Int32>, direction: SkyMark, recordedTick: Int
) -> TraceResult {
  let checked = result.checking(direction, at: recordedTick, within: 2, radiusDegrees: 2.5)
  let visibleHits = checked.filteringHits { hit in
    guard let id = hit.pass.arc.norad else { return false }
    return visible.contains(id)
  }
  return TraceMatcher.answers(visibleHits)
}
```

The recorded tick is in seconds from the fleet origin. Only use tolerances supported by your measurement. Skip `checking` when you only have a rough midpoint. Both operations preserve the order of surviving hits and can only reduce confidence. A single displayed result may still be weak.

## How matching works

1. **Predict visible intervals.** SGP4 propagates the orbital elements. A WGS84 observer projects each position into the local sky. The optical mask accounts for twilight, Earth shadow, the elevation floor and the skyline.
2. **Compare geometry.** The matcher suppresses small hand movements, preserves the endpoints and resamples the stroke at 17 positions equally spaced by angular distance. This keeps pen speed out of the motion estimate.
3. **Rank segments.** The search filters by time, endpoints, direction, path length and optional duration. It scores angular disagreement and keeps the best segment per fleet index. [Limits.swift](Sources/OrbitTrace/Limits.swift) documents the thresholds.
4. **Report uncertainty.** A close runner-up, a short stroke or a consistent parallel offset can prevent a strong identification. `TraceMatcher.answers` optionally groups companions of the ISS or Tiangong only when all 17 simultaneous 3D separations are strictly below 1 km. Ordinary formation flights stay separate.

## Where it can fail

- A missing object can leave a convincing alternative. A stale orbit or a mistaken time or site can shift the real track outside the search window.
- Closely spaced satellites can produce nearly identical projections. Even a small directional offset can change their order.
- A short stroke, a reversal or an inaccurate duration can reject the true match. The visibility model does not account for clouds or measured apparent brightness.
- The large-catalog path is limited to selected low-Earth orbits. A full, unfiltered Active feed exceeds the 2,048-object fleet limit. Use a contemporaneous subset of GP records.

## Independent geometry check

`swift test` compares six topocentric positions against fixed Skyfield 1.55 values for four vehicles at six public sites. The maximum differences were 0.003327° in elevation, 0.084563° in azimuth and 0.026812 km in slant range. This checks propagation and observer geometry separately from identification.

To reproduce the reference values in a local Python environment with Skyfield 1.55 installed, run `python3 Scripts/reference_skyfield.py`. The script uses built-in time scales, a WGS84 observer and no atmospheric refraction.

## Data and licenses

- Original code is available under the [MIT License](LICENSE).
- The bundled [SGP4 implementation and license](Sources/COrbit/ThirdParty/SGP4/LICENSE) come from [Brandon Rhodes’s sgp4 2.27](https://pypi.org/project/sgp4/2.27/), based on Vallado and colleagues’ implementation. Local adjustments cover source encoding, declarations, initializers, input parsing and support for nine-digit catalog numbers.
- Orbital elements come from USSPACECOM and the 18th Space Defense Squadron via [CelesTrak GP data](https://celestrak.org/NORAD/documentation/gp-data-formats.php). [FirstLight.json](Sources/TraceBench/Fixtures/FirstLight.json) and [HoldoutGP.json](Sources/TraceBench/Fixtures/HoldoutGP.json) are disjoint selections from the [Active group](https://celestrak.org/NORAD/elements/gp.php?GROUP=active&FORMAT=JSON) on 27 December 2026 UTC. [Elements.json](Tests/OrbitTraceTests/Fixtures/Elements.json) contains NORAD 20580, 25544, 27424 and 48274 from 25 December 2026 UTC. Live catalog responses change over time. The code license covers the original software. The orbital records retain their source attribution.
