import OrbitTrace
import XCTest

final class TraceEvidenceTests: XCTestCase {
  private func pass(_ id: Int, gap: Bool = false) -> Overflight {
    let points = (0...40).map {
      Sight(
        t: $0, az: 340 + Double($0), alt: 32, km: 740, sun: -15,
        shadow: gap && $0 == 10)
    }
    return Overflight(Arc(vehicle: id, points: points, norad: Int32(1000 + id)), Skyline())
  }

  private func hit(_ id: Int, _ score: Double = 0, gap: Bool = false) -> TraceHit {
    TraceHit(pass: pass(id, gap: gap), first: 12, last: 38, error: 0.1, score: score)
  }

  func testDroppingAnIdenticalPassDoesNotManufactureConfidence() {
    let a = pass(7)
    let b = pass(9)
    let marks = a.arc.points.map(SkyMark.init)
    let both = TraceMatcher.search(marks, at: 20, tolerance: 2, passes: [a, b], observed: 40)
    XCTAssertEqual(both.status, .ambiguous)
    for remaining in [a, b] {
      let naive = TraceMatcher.search(
        marks, at: 20, tolerance: 2, passes: [remaining], observed: 40)
      XCTAssertTrue(naive.strong)
      let filtered = both.filteringHits { $0.id == remaining.arc.vehicle }
      XCTAssertEqual(filtered.status, .single)
      XCTAssertEqual(filtered.hits.map(\.id), [remaining.arc.vehicle])
      XCTAssertFalse(filtered.strong)
    }
  }

  func testRemovingLeaderCannotPromoteRunnerUp() {
    let strong = TraceResult(status: .single, hits: [hit(7), hit(9, 4)], strong: true)
    XCTAssertTrue(strong.filteringHits { $0.id == 7 }.strong)
    XCTAssertFalse(strong.filteringHits { $0.id == 9 }.strong)
    XCTAssertEqual(strong.filteringHits { _ in false }.status, .absent)
    XCTAssertEqual(TraceResult(status: .messy).filteringHits { _ in true }.status, .messy)
  }

  func testAClockCannotResolveCoincidentDirections() {
    let a = pass(7)
    let b = pass(9)
    let marks = a.arc.points.map(SkyMark.init)
    let alternative = TraceMatcher.search(marks, at: 20, tolerance: 2, passes: [b], observed: 40)
    XCTAssertTrue(alternative.checking(marks[0], at: 0, within: 0, radiusDegrees: 0).strong)
    let full = TraceMatcher.search(marks, at: 20, tolerance: 2, passes: [a, b], observed: 40)
    XCTAssertFalse(full.checking(marks[0], at: 0, within: 0, radiusDegrees: 0).strong)
  }

  func testTimingIncludesBoundaryAndWrapsNorth() {
    let r = TraceResult(status: .single, hits: [hit(1)], strong: true)
    let mark = SkyMark(359, 32)
    XCTAssertTrue(r.checking(mark, at: 21, within: 2, radiusDegrees: 0.01).strong)
    let veto = r.checking(mark, at: 21, within: 1, radiusDegrees: 0.01)
    XCTAssertFalse(veto.strong)
    XCTAssertEqual(veto.status, r.status)
    XCTAssertEqual(veto.hits.map(\.id), [1])
    XCTAssertFalse(veto.checking(mark, at: 19, within: 0, radiusDegrees: 1).strong)
  }

  func testTimeEvidenceCannotCrossAnOpticalGap() {
    let r = TraceResult(status: .single, hits: [hit(1, gap: true)], strong: true)
    XCTAssertFalse(r.checking(SkyMark(345, 32), at: 5, within: 1, radiusDegrees: 2).strong)
    XCTAssertTrue(r.checking(SkyMark(355, 32), at: 15, within: 0, radiusDegrees: 0).strong)
  }

  func testInvalidTimeOrDirectionFailsClosed() {
    let r = TraceResult(status: .single, hits: [hit(1)], strong: true)
    let point = SkyMark(0, 32)
    for t in [Int.min, -1, 86401, Int.max] {
      XCTAssertFalse(r.checking(point, at: t, within: 2, radiusDegrees: 2).strong)
    }
    for dt in [-1, 901, Int.max] {
      XCTAssertFalse(r.checking(point, at: 20, within: dt, radiusDegrees: 2).strong)
    }
    for radius in [-1.0, 180, .nan, .infinity] {
      XCTAssertFalse(r.checking(point, at: 20, within: 2, radiusDegrees: radius).strong)
    }
    for bad in [SkyMark(.nan, 32), SkyMark(0, 91), SkyMark(0, -.infinity)] {
      XCTAssertFalse(r.checking(bad, at: 20, within: 2, radiusDegrees: 2).strong)
    }
  }
}
