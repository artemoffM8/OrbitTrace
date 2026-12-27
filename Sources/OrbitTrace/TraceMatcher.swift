import Foundation
import simd

/// Match ordered spherical arcs by distance along the curve. Drawing speed and
/// point density never set the apparent speed of a spacecraft.
public enum TraceMatcher {
  private struct Curve {
    let rays: [V3]
    let lengths: [Double]
    var total: Double { lengths.last ?? 0 }
    init(_ points: [V3]) {
      rays = points
      var d = [0.0]
      for (p, q) in zip(points, points.dropFirst()) { d.append(d.last! + SkyMark.angle(p, q)) }
      lengths = d
    }
    func sample(_ first: Int, _ last: Int) -> [V3] {
      var j = first + 1
      var result = [rays[first]]
      for i in 1..<TraceLimits.intervals {
        let d =
          lengths[first] + Double(i) / Double(TraceLimits.intervals)
          * (lengths[last] - lengths[first])
        while j < last && lengths[j] < d { j += 1 }
        let f =
          (d - lengths[j - 1]) / max(TraceLimits.interpolationFloor, lengths[j] - lengths[j - 1])
        result.append(simd_normalize(rays[j - 1] + (rays[j] - rays[j - 1]) * f))
      }
      return result + [rays[last]]
    }
  }

  /// Ranks visible segments by agreement with an ordered sky trace.
  /// The midpoint tick is relative to the fleet origin. Tolerance and optional duration are in seconds.
  public static func search(
    _ marks: [SkyMark], at tick: Int, tolerance: Int, passes: [Overflight], observed: Int? = nil
  ) -> TraceResult {
    guard !marks.isEmpty else { return TraceResult(status: .empty) }
    let time = ObservationTime(tick: tick, tolerance: tolerance, observed: observed)
    guard time.isValid, validCoordinates(marks) else { return TraceResult(status: .messy) }

    let line = smoothedCurve(marks)
    guard line.rays.count >= 2, line.total >= TraceLimits.minimumLength else {
      return TraceResult(status: .short)
    }
    let span = SkyMark.angle(line.rays[0], line.rays[line.rays.count - 1])
    guard span >= TraceLimits.minimumSpan,
      line.total <= span * TraceLimits.stretch + TraceLimits.stretchAllowance,
      span < TraceLimits.maximumSpan
    else {
      return TraceResult(status: .messy)
    }
    let stroke = Stroke(line, span: span)
    let hits = rankedMatches(for: stroke, time: time, passes: passes)
    return classify(hits, stroke: stroke, time: time)
  }

  private struct ObservationTime {
    let tick, tolerance: Int
    let observed: Int?

    var isValid: Bool {
      if let observed, !TraceLimits.observedSeconds.contains(observed) { return false }
      return (0...Int(duration)).contains(tick) && TraceLimits.toleranceSeconds.contains(tolerance)
    }

    func overlaps(_ first: Int, _ last: Int) -> Bool {
      first <= tick + tolerance && last >= tick - tolerance
    }

    // Only the reported duration constrains motion. Drawing speed is irrelevant.
    func deviation(seconds: Int) -> Double {
      observed.map { abs(Double(seconds - $0)) / Double($0) } ?? 0
    }
  }

  private static func validCoordinates(_ marks: [SkyMark]) -> Bool {
    marks.count <= TraceLimits.markLimit
      && marks.allSatisfy { $0.az.isFinite && TraceLimits.altitude.contains($0.alt) }
  }

  private static func smoothedCurve(_ marks: [SkyMark]) -> Curve {
    var rays = [marks[0].ray]
    for mark in marks.dropFirst()
    where simd_distance_squared(rays.last!, mark.ray) > TraceLimits.minimumStepSquared {
      rays.append(mark.ray)
    }
    // Smooth only the interior, always using the original neighbours.
    let raw = rays
    if raw.count > 2 {
      for i in 1..<(raw.count - 1) {
        rays[i] = simd_normalize(raw[i] * 2 + raw[i - 1] + raw[i + 1])
      }
    }
    return Curve(rays)
  }

  private struct Stroke {
    let samples: [V3]
    let direction: V3
    let span, length: Double
    let pointCount: Int
    let endLimit, rmsLimit, chordSquared: Double

    init(_ line: Curve, span: Double) {
      self.span = span
      length = line.total
      pointCount = line.rays.count
      samples = line.sample(0, pointCount - 1)
      direction = simd_normalize(line.rays[pointCount - 1] - line.rays[0])
      endLimit = min(
        TraceLimits.endpointRange.upperBound,
        max(TraceLimits.endpointRange.lowerBound, span * TraceLimits.endpointFraction))
      rmsLimit = min(
        TraceLimits.rmsRange.upperBound,
        max(TraceLimits.rmsRange.lowerBound, span * TraceLimits.rmsFraction))
      chordSquared = 4 * pow(sin(endLimit * degrees / 2), 2)
    }
  }

  private static func rankedMatches(
    for stroke: Stroke, time: ObservationTime, passes: [Overflight]
  ) -> [TraceHit] {
    var best = [Int: TraceHit]()
    for pass in passes where time.overlaps(pass.arc.start, pass.arc.end) {
      for window in pass.spans where time.overlaps(window.first.t, window.last.t) {
        collectMatches(in: window, pass: pass, stroke: stroke, time: time, best: &best)
      }
    }
    // Quantise only for ranking. Keep the unrounded scores for confidence.
    return best.values.sorted {
      let a = Int(($0.score * TraceLimits.rankingScale).rounded())
      let b = Int(($1.score * TraceLimits.rankingScale).rounded())
      return a == b ? $0.id < $1.id : a < b
    }
  }

  private static func collectMatches(
    in window: Interval, pass: Overflight, stroke: Stroke, time: ObservationTime,
    best: inout [Int: TraceHit]
  ) {
    guard window.seconds >= TraceLimits.minimumWindow else { return }
    let base = window.first.t
    let directions = (base...window.last.t).map { SkyMark(pass.arc.at($0)).ray }
    let starts = endpointIndices(
      near: stroke.samples[0], in: directions, limit: stroke.chordSquared)
    guard !starts.isEmpty else { return }
    let ends = endpointIndices(
      near: stroke.samples.last!, in: directions, limit: stroke.chordSquared)
    guard !ends.isEmpty else { return }
    let model = Curve(directions)
    for i in starts {
      for j in ends where j > i {
        guard let fit = evaluate(i...j, in: model, base: base, stroke: stroke, time: time),
          fit.score < (best[pass.arc.vehicle]?.score ?? .infinity)
        else { continue }
        best[pass.arc.vehicle] = TraceHit(
          pass: pass, first: base + i, last: base + j, error: fit.rms, score: fit.score)
      }
    }
  }

  private static func endpointIndices(near point: V3, in rays: [V3], limit: Double) -> [Int] {
    func distance(_ i: Int) -> Double { simd_distance_squared(point, rays[i]) }
    let indices = rays.indices.filter { distance($0) <= limit }
    guard indices.count > TraceLimits.exhaustiveCount else { return indices }
    // Cover the whole interval for a slow pass and retain its closest second.
    let nearest = indices.min { distance($0) < distance($1) }!
    let steps = TraceLimits.endpointIntervals
    return (0...steps).map { indices[$0 * (indices.count - 1) / steps] } + [nearest]
  }

  private static func evaluate(
    _ segment: ClosedRange<Int>, in model: Curve, base: Int, stroke: Stroke, time: ObservationTime
  ) -> (rms: Double, score: Double)? {
    let i = segment.lowerBound
    let j = segment.upperBound
    let shift = abs(base + (i + j) / 2 - time.tick)
    guard shift <= time.tolerance else { return nil }
    let deviation = time.deviation(seconds: j - i)
    guard deviation <= TraceLimits.durationDeviation else { return nil }
    let length = model.lengths[j] - model.lengths[i]
    guard length >= TraceLimits.minimumLengthRatio * stroke.span,
      length <= TraceLimits.maximumLengthRatio * stroke.length
    else { return nil }
    let heading = simd_dot(stroke.direction, simd_normalize(model.rays[j] - model.rays[i]))
    guard heading >= TraceLimits.minimumHeadingCosine else { return nil }
    let fit = errors(stroke.samples, model.sample(i, j))
    guard fit.rms <= stroke.rmsLimit, fit.worst <= stroke.endLimit * TraceLimits.peakErrorFactor
    else { return nil }
    let score =
      TraceLimits.durationWeight * max(0, deviation - TraceLimits.freeDeviation) + fit.rms
      + TraceLimits.timeWeight * Double(shift)
      / Double(max(1, time.tolerance))
      + TraceLimits.headingWeight * (1 - heading) + TraceLimits.lengthWeight
      * abs(length - stroke.span)
    return (fit.rms, score)
  }

  private static func errors(_ pen: [V3], _ model: [V3]) -> (rms: Double, worst: Double) {
    var sum = 0.0
    var worst = 0.0
    for k in pen.indices {
      let error = SkyMark.angle(pen[k], model[k])
      sum += error * error
      worst = max(worst, error)
    }
    return (sqrt(sum / Double(pen.count)), worst)
  }

  private static func classify(_ hits: [TraceHit], stroke: Stroke, time: ObservationTime)
    -> TraceResult
  {
    guard let top = hits.first else { return TraceResult(status: .absent) }
    let gap = hits.count > 1 ? hits[1].score - top.score : Double.infinity
    let steady =
      time.observed.map {
        abs(top.last - top.first - $0)
          <= max(TraceLimits.strongDurationFloor, $0 / TraceLimits.strongDurationDivisor)
      } ?? true
    let drift = meanDrift(from: stroke.samples, to: top)
    let strong =
      gap >= TraceLimits.strongGap && drift <= TraceLimits.strongDrift
      && stroke.span >= TraceLimits.strongSpan && stroke.pointCount >= TraceLimits.strongPoints
      && steady
      && top.error
        <= (time.observed == nil ? TraceLimits.strongUntimedRMS : TraceLimits.strongTimedRMS)
      && abs(top.mid - time.tick) <= TraceLimits.strongShift(time.tolerance)
    return TraceResult(
      status: gap < TraceLimits.ambiguousGap ? .ambiguous : .single, hits: hits, strong: strong)
  }

  // A persistent offset suggests a parallel track even with low RMS error.
  private static func meanDrift(from pen: [V3], to hit: TraceHit) -> Double {
    let reference = Curve(hit.segment().map { $0.ray })
    let matched = reference.sample(0, reference.rays.count - 1)
    var bias = V3.zero
    for k in pen.indices { bias += pen[k] - matched[k] }
    return simd_length(bias) / Double(pen.count) / degrees
  }
}
