// Keep the calibrated values together. Angles are in degrees and time is in seconds.
enum TraceLimits {
  // Stroke input and sampling.
  static let markLimit = 2048  // Bound memory and work on untrusted strokes.
  static let altitude = 0.0...90.0  // From the local horizon to the zenith.
  static let observedSeconds = 3...900  // Accept elapsed times from 3 s through 15 min.
  static let toleranceSeconds = 0...900  // Maximum permitted midpoint uncertainty.
  static let minimumStepSquared = 0.000035  // Ignore tiny pen movements on the unit sphere.
  static let minimumLength = 6.0  // Require useful angular travel after smoothing.
  static let minimumSpan = 5.0  // Reject nearly closed loops.
  static let maximumSpan = 172.0  // Near-antipodal endpoints give unstable headings.
  static let stretch = 1.6  // Maximum path length relative to endpoint separation.
  static let stretchAllowance = 1.0  // Extra travel allowed for hand jitter.
  static let intervals = 16  // Compare 17 evenly spaced points including both endpoints.
  static let interpolationFloor = 1e-10  // Avoid division by zero for repeated directions.

  // Candidate selection.
  static let minimumWindow = 3  // Require at least three visible one-second samples.
  static let endpointRange = 4.5...10.0  // Bounds on the angular radius of each endpoint search.
  static let endpointFraction = 0.42  // Scale the search radius with stroke span.
  static let rmsRange = 2.8...6.5  // Bounds on allowable RMS angular error.
  static let rmsFraction = 0.29  // Scale RMS tolerance with stroke span.
  static let exhaustiveCount = 12  // Try every eligible second up to this count.
  static let endpointIntervals = 10  // Otherwise try eleven spaced seconds plus the nearest.
  static let durationDeviation = 0.5  // Reject segments more than 50% off the reported duration.
  static let minimumLengthRatio = 0.58  // Model length relative to endpoint separation.
  static let maximumLengthRatio = 1.55  // Model length relative to the smoothed stroke.
  static let minimumHeadingCosine = 0.83  // Require travel in roughly the same direction.
  static let peakErrorFactor = 1.25  // Cap the worst sample relative to the endpoint radius.

  // Score penalties and ordering.
  static let freeDeviation = 0.15  // Ignore duration errors up to 15% when scoring.
  static let durationWeight = 4.0  // Cost per unit of excess fractional duration error.
  static let timeWeight = 0.85  // Cost at the edge of the midpoint tolerance.
  static let headingWeight = 3.0  // Cost per unit of cosine loss.
  static let lengthWeight = 0.06  // Cost per degree of length mismatch.
  static let rankingScale = 10_000.0  // Tie scores rounded to four decimal places by fleet index.
  static let ambiguousGap = 1.6  // Smaller gaps leave the top two candidates ambiguous.

  // Confidence is deliberately stricter than a single best match.
  static let evidenceRadius = 0.0..<180.0  // A full sphere provides no directional evidence.
  static let strongGap = 2.2  // Required lead over the runner-up.
  static let strongDrift = 0.5  // Cap systematic displacement between parallel tracks.
  static let strongSpan = 20.0  // Shorter strokes lack directional evidence.
  static let strongPoints = 5  // Minimum number of distinct input directions.
  static let strongDurationFloor = 3  // Allow at least three seconds of duration error.
  static let strongDurationDivisor = 5  // Otherwise allow one fifth of elapsed time, rounded down.
  static let strongUntimedRMS = 0.85  // Stricter RMS bound when duration is unknown.
  static let strongTimedRMS = 1.05  // RMS bound with independent duration evidence.
  static let strongShiftCap = 45  // Absolute midpoint error allowed for high confidence.
  static func strongShift(_ tolerance: Int) -> Int {
    // Limit the midpoint error to two thirds of the search window, rounded down.
    min(strongShiftCap, 2 * tolerance / 3)
  }

  // Distinguish angular similarity from physical proximity to a station.
  static let simultaneousSeconds = 2  // Compare start, midpoint and end within this time.
  static let coincidentAngle = 0.1  // Strict angular bound at all three comparison times.
  static let stationDistanceSquared = 1.0  // Strictly below 1 km² at every time sample.
  static let stationIDs: Set<Int32> = [25544, 48274]  // Only ISS and Tiangong group companions.
}

// Resource bounds and eligibility limits are independent of match confidence.
enum CatalogLimits {
  static let csvBytes = 24_000_000  // Bound an unfiltered GP download before parsing.
  static let csvFields = 64  // Maximum number of columns per CSV record.
  static let fieldBytes = 512  // Limit a single decoded field, including quoted values.
  static let recordCount = 60_000  // Maximum number of data rows before filtering.
  static let nameBytes = 160  // Reject unusually long object identifiers.
  static let jsonFiles = 1...4  // Number of selected element sets in a single import.
  static let jsonBytes = 2_000_000  // Per-file limit for a selected catalog.
  static let vehicles = 2048  // Maximum size of the fleet sent to the propagator.
  static let eagerFleet = 64  // Larger fleets use the packed pass scanner and tighter orbit bounds.
  static let sampleStep = 12.0  // Time between precomputed states in seconds.
  static let padding = 3600.0  // Seconds of extra propagation on each side of the day.
  static let epochSpread = 21.0 * 3600  // Limit epoch skew across the fleet to 21 hours.
  static let leadTime = 6.0 * 3600  // Start a large replay six hours before the newest epoch hour.
  static let revolutions = 11.6...16.2  // Exclusive daily mean motion bounds for large LEO sets.
  static let eccentricity = 0.015  // Select near-circular orbits for the fast scan.
  static let drag = 0.1  // Maximum absolute BSTAR term.
  static let derivative = 0.02  // Absolute bound on each GP mean motion derivative.
  static let cachedSeries = 8  // Bound the number of resident lazy sample arrays.
}

enum PassLimits {
  static let twilight = -6.0  // Sun must be at or below civil twilight for an optical span.
  static let horizonMargin = -200.0  // Vertical km below which a 12-second bin cannot rise.
  static let workers = 8  // Upper bound on simultaneous scan buffers.
  static let samples = Int(duration) + 1  // Include both midnight samples in a one-day scan.
  static let bonusSeconds = 30.0  // One extra ranking point per 30 visible seconds.
  static let maximumBonus = 12.0  // Cap the advantage of long passes.
  static let hiddenPenalty = 100.0  // Rank fully obscured passes below visible ones.
}
