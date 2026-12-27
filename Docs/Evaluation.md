# When the right satellite is missing

A single bright point can fit two satellite orbits. Removing the correct object from the catalog can make the other one look more convincing, even though its angular error stays exactly the same.

## Three experiments

1. **Complete input.** Search the supplied fleet with an estimated midpoint and duration. Compare the top NORAD ID with the simulated target.
2. **Missing target.** Remove every pass of that object before searching. Every strong result is now a false identification. Repeat with an extra timestamp on the first observed direction. The check receives the direction, its measured tick and tolerances. It never sees the target ID or any removed pass.
3. **Hidden target.** Search first, then hide the target with `filteringHits`. This models a display filter when the broader catalog is still available. It cannot solve missing data. Removing the leader or the runner-up never increases confidence.

| Simulated sample | Lines | First | In results | Ambiguous | Strong | Strong errors | Missing, strong | Missing, with clock | Hidden, strong |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| FirstLight · Chamonix | 1,295 | 1,267 | 1,295 | 294 | 599 | 0 | 12 | 8 | 0 |
| Skyfield · Wellington | 497 | 491 | 497 | 63 | 238 | 0 | 5 | 1 | 0 |
| Skyfield · Berlin | 325 | 324 | 324 | 34 | 138 | 0 | 0 | 0 | 0 |
| Skyfield combined | 822 | 815 | 821 | 97 | 376 | 0 | 5 | 1 | 0 |

All 599 and 376 strong answers with a present target survived the timing check. There were no strong matches for the reversed strokes in these runs. Confidence is a decision rule with no calibrated probability. These are counts of simulated strokes. Some share a satellite or an orbit, so they are not independent trials or measured field accuracy.

## Anatomy of the twelve FirstLight errors

Every original result was ambiguous. Removing the target left one candidate in eight cases and multiple candidates in four. The lead over the next candidate grew enough to cross the confidence threshold. A lone candidate has an infinite score gap.

| Target and alternative, NORAD IDs | Lines in the original benchmark | Still strong with clock |
| --- | --- | ---: |
| ISS and Crew Dragon 13 · 25544 / 100882 | 170, 172, 603 | 3 |
| TerraSAR-X and TanDEM-X · 31698 / 36605 | 213, 214, 631, 886, 887 | 5 |
| OneWeb · 48978 / 48987 | 174, 177 | 0 |
| Starlink · 65095 → 58776 and 66268 → 62315 | 193, 1006 | 0 |

The clock rejects the four displaced alternatives. The remaining eight cases share nearly simultaneous motion. A docked pair and two spacecraft flying in formation can both appear coincident. The audit scores the exact catalog ID before any observer-facing grouping. TerraSAR-X and TanDEM-X remain separate answers.

For the additional check, a simulated clock records the first mark with at most two seconds of error. The matcher tests the original mark against the leading pass across that interval with a 2.5° angular radius. FirstLight cycles through offsets of −2 to +2 seconds. Skyfield samples them with a separate seeded draw. Use this check only when such a timestamp exists. It can only veto an existing strong result. Reusing the estimated midpoint or the time of drawing would introduce false precision.

## Independent Skyfield sample

[The generator](../Scripts/make_holdout.py) never calls OrbitTrace. Before evaluating the matcher we froze two sites, 1,536 NORAD IDs disjoint from FirstLight, and 822 strokes of 768 distinct objects. The input GP snapshot date and SGP4 model family are shared with FirstLight. This tests generalization to other orbits, sites and noise rather than to a different epoch or actual sightings. Future changes can use this set for regression testing. A fresh sample will be needed to evaluate a rule tuned on these results.

- **Catalog.** The same public CelesTrak Active snapshot yielded 11,786 eligible low-Earth objects outside FirstLight. The script orders them by a deterministic hash of NORAD ID and takes the first 1,536.
- **Optical selection.** On 27 December 2026 UTC, the two 100-minute windows start at 08:40 in Wellington and 16:00 in Berlin. A ten-second grid requires elevation above 12°, Sun below −7° and an 80 km buffer outside a cylindrical Earth shadow. A fixed approximate solar direction is valid only for this short experiment. There is no brightness or cloud model.
- **Strokes.** The generator uses Skyfield and WGS84 without refraction, 7–16 uneven samples over 60–140 seconds, a shared azimuth bias up to 0.5° and Gaussian jitter of 0.75° in azimuth and 0.65° in elevation. Midpoints can be off by 60 seconds. Durations vary by up to 15% before rounding. Search tolerance is 120 seconds.
- **Failures retained.** Wellington line 486 still picked 54805 when 53570 was removed. Berlin line 107 had only 4.93° between its endpoints, below the 5° minimum. It was rejected as messy and remains in the denominator.

## Reproduce

Run `./check.sh` to check the original counters and all three site vectors. For the individual cases run

```sh
swift run -c release trace-bench --audit
```

The `evidence` columns count lines, top choices that were correct, targets retained anywhere, strong answers, wrong strong answers, ambiguous results, strong answers after removal, clock-checked strong answers, checked errors, checked answers after removal, strong answers after hiding, and strong answers after reversal.

The benchmark uses fixed JSON and runs offline. To regenerate the independent lines with Python 3.11, Skyfield 1.55, sgp4 2.27 and NumPy 2.4.6 installed, run

```sh
out=$(mktemp -d)
python3 Scripts/make_holdout.py --out "$out"
cmp "$out/HoldoutLines.json" Sources/TraceBench/Fixtures/HoldoutLines.json
```

The original Active download is optional. The script accepts it via `--active` only if its digest matches the archived snapshot. No live feed is required.

| Frozen input | SHA-256 |
| --- | --- |
| Active snapshot | `58277eac9e28725eee98275f355335aac31a2747c1d82411f975e885d2ed5fb4` |
| HoldoutGP.json | `3601a792f3457788586883e68251593e02055bb5dd2223a7f2aad5c6b95ddeaa` |
| HoldoutLines.json | `95ac01aca31d44359796f76463830bbc5a84305b13862cb009c907be1975a4fa` |
