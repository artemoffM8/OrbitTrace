import simd

extension TraceMatcher {
  /// Checks simultaneous 3D separation at 17 times, interpolating Cartesian positions.
  public static func sameTrack(_ a: TraceHit, _ b: TraceHit) -> Bool {
    let start = min(a.first, b.first)
    let end = max(a.last, b.last)
    guard start < end, start >= max(a.pass.arc.start, b.pass.arc.start),
      end <= min(a.pass.arc.end, b.pass.arc.end),
      min(a.last, b.last) > max(a.first, b.first)
    else { return false }
    func position(_ arc: Arc, _ t: Double) -> V3 {
      let i = Int(t)
      let p = arc.at(i)
      let v = SkyMark(p).ray * p.km
      if Double(i) == t { return v }
      let q = arc.at(i + 1)
      return v + (SkyMark(q).ray * q.km - v) * (t - Double(i))
    }
    for k in 0...TraceLimits.intervals {
      let t = Double(start) + Double(end - start) * Double(k) / Double(TraceLimits.intervals)
      guard
        simd_distance_squared(position(a.pass.arc, t), position(b.pass.arc, t))
          < TraceLimits.stationDistanceSquared
      else {
        return false
      }
    }
    return true
  }
  /// Combines only direct station companions and preserves the order of the remaining hits.
  public static func grouped(_ candidates: [TraceHit]) -> [TraceHit] {
    func station(_ hit: TraceHit) -> Bool {
      guard let id = hit.pass.arc.norad else { return false }
      return TraceLimits.stationIDs.contains(id)
    }
    let stations = candidates.filter(station)
    guard !stations.isEmpty, candidates.count > 1 else { return candidates }
    var children = [Int: [Int]]()
    var attached = Set<Int>()
    for hit in candidates where !station(hit) {
      // Compare each spacecraft directly to a station. Formation flying,
      // angular overlap and proximity to another companion are insufficient.
      guard let primary = stations.first(where: { sameTrack($0, hit) }) else { continue }
      children[primary.id, default: []].append(hit.id)
      attached.insert(hit.id)
    }
    return candidates.compactMap { hit in
      guard !attached.contains(hit.id) else { return nil }
      var result = hit
      result.companions = children[hit.id] ?? []
      return result
    }
  }

  /// The catalog search is an audit trail with one hit per NORAD ID.
  /// Group only the observer-facing answers. Never manufacture a strong
  /// identification by hiding another catalog entry.
  public static func answers(_ result: TraceResult) -> TraceResult {
    let answers = grouped(result.hits)
    guard answers.count != result.hits.count, let best = answers.first else { return result }
    let ambiguous = answers.count > 1 && answers[1].score - best.score < TraceLimits.ambiguousGap
    return TraceResult(
      status: ambiguous ? .ambiguous : .single, hits: answers,
      strong: result.strong && result.hits.first?.id == best.id)
  }
}
