import Foundation
import simd

/// A direction on the local sky. Keep angles instead of pixels across resizes.
public struct SkyMark: Equatable {
  public let az, alt: Double
  public init(_ a: Double, _ h: Double) {
    az = HorizonViewport.bearing(a)
    alt = h
  }
  public init(_ s: Sight) { self.init(s.az, s.alt) }
  public var ray: V3 {
    let a = az * degrees
    let h = alt * degrees
    return V3(sin(a) * cos(h), cos(a) * cos(h), sin(h))
  }
  public static func angle(_ a: V3, _ b: V3) -> Double {
    2 * asin(min(1, simd_distance(a, b) * 0.5)) / degrees
  }
}

/// The best fitting visible segment for one fleet entry, with inclusive second offsets.
public struct TraceHit: Identifiable {
  public let pass: Overflight
  public let first, last: Int
  /// RMS angular error in degrees and the composite ranking cost. Lower values fit better.
  public let error, score: Double
  /// Index into the input fleet. Read the corresponding vehicle’s id for the NORAD number.
  public var id: Int { pass.arc.vehicle }
  public internal(set) var companions: [Int]
  public init(
    pass: Overflight, first: Int, last: Int, error: Double, score: Double, companions: [Int] = []
  ) {
    self.pass = pass
    self.first = first
    self.last = last
    self.error = error
    self.score = score
    self.companions = companions
  }
  public func represents(_ index: Int) -> Bool { id == index || companions.contains(index) }
  public var mid: Int { (first + last) / 2 }
  public func segment(pad: Int = 0) -> [SkyMark] {
    let a = pass.arc
    return (max(a.start, first - pad)...min(a.end, last + pad)).map { SkyMark(a.at($0)) }
  }
}

/// A ranked set of candidates and a separate, conservative confidence decision.
public struct TraceResult {
  /// Distinguishes rejected strokes, missing matches and close alternatives.
  public enum Status { case empty, short, messy, absent, single, ambiguous }
  public let status: Status
  public let hits: [TraceHit]
  /// True when the leading match passes all separation and quality checks.
  public let strong: Bool
  public init(status: Status, hits: [TraceHit] = [], strong: Bool = false) {
    self.status = status
    self.hits = hits
    self.strong = strong
  }
  /// Whether the two leading tracks appear coincident in angle and time.
  public var indistinguishable: Bool {
    guard hits.count >= 2 else { return false }
    let a = hits[0]
    let b = hits[1]
    let seconds = TraceLimits.simultaneousSeconds
    guard abs(a.mid - b.mid) <= seconds, abs(a.first - b.first) <= seconds,
      abs(a.last - b.last) <= seconds
    else {
      return false
    }
    return [a.first, a.mid, a.last].allSatisfy { t in
      SkyMark.angle(SkyMark(a.pass.arc.at(t)).ray, SkyMark(b.pass.arc.at(t)).ray)
        < TraceLimits.coincidentAngle
    }
  }
}
