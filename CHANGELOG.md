# Changelog

## 1.0.0

- Added `TraceResult.filteringHits` to preserve uncertainty when hiding candidates from a broader search.
- Added `TraceResult.checking(_:at:within:radiusDegrees:)` to check a leading match against a separately timed direction. Existing searches retain their original ranking and confidence rule.
- Added [a reproducible false-positive audit](Docs/Evaluation.md) and 822 simulated Skyfield strokes from a disjoint fleet. Use `swift run -c release trace-bench --audit` for line-level diagnostics.
- Added a macOS GitHub Actions workflow for package tests and all benchmark counters. Search latency above 1 ms remains a warning.
