import Foundation

extension TraceResult {
  /// Limits an existing ranking to the requested hits. Filtering can never
  /// promote a runner-up or turn an uncertain identification into a strong one.
  /// Apply before station grouping when filtering individual catalog entries.
  public func filteringHits(_ include: (TraceHit) -> Bool) -> TraceResult {
    guard let original = hits.first else { return self }
    let keepsLeader = include(original)
    var remaining = keepsLeader ? [original] : []
    remaining.append(contentsOf: hits.dropFirst().filter(include))
    guard let top = remaining.first else { return TraceResult(status: .absent) }
    let ambiguous = remaining.count > 1 && remaining[1].score - top.score < TraceLimits.ambiguousGap
    return TraceResult(
      status: ambiguous ? .ambiguous : .single, hits: remaining,
      strong: strong && keepsLeader)
  }

  /// Vetoes a strong match if a separately timed direction contradicts it.
  /// Use an observation time in seconds from the fleet origin, never drawing time.
  /// The tolerances are inclusive. Invalid evidence fails closed. Ranking and
  /// the original geometric status are preserved even when confidence is lost.
  public func checking(
    _ mark: SkyMark, at tick: Int, within seconds: Int, radiusDegrees: Double
  ) -> TraceResult {
    guard strong, let leader = hits.first else { return self }
    let weak = TraceResult(status: status, hits: hits, strong: false)
    guard (0...Int(duration)).contains(tick), TraceLimits.toleranceSeconds.contains(seconds),
      mark.az.isFinite, TraceLimits.altitude.contains(mark.alt),
      TraceLimits.evidenceRadius.contains(radiusDegrees),
      let span = leader.pass.spans.first(where: {
        $0.first.t <= leader.first && leader.last <= $0.last.t
      })
    else { return weak }
    let lower = max(span.first.t, tick - seconds)
    let upper = min(span.last.t, tick + seconds)
    guard lower <= upper else { return weak }
    let ray = mark.ray
    for t in lower...upper {
      let predicted = SkyMark(leader.pass.arc.at(t)).ray
      if SkyMark.angle(predicted, ray) <= radiusDegrees { return self }
    }
    return weak
  }
}
