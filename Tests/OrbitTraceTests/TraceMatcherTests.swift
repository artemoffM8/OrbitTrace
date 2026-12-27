import OrbitTrace
import XCTest

final class TraceMatcherTests: XCTestCase {
  private func pass(_ index: Int, _ norad: Int32, range: Double = 900, miss: Int? = nil)
    -> Overflight
  {
    let points = (0...16).map { tick in
      Sight(
        t: tick, az: HorizonViewport.bearing(340 + 2.5 * Double(tick)), alt: 30,
        km: tick == miss ? 902 : range, sun: -12, shadow: false)
    }
    return Overflight(Arc(vehicle: index, points: points, norad: norad), Skyline())
  }

  private func hit(_ pass: Overflight) -> TraceHit {
    TraceHit(pass: pass, first: 0, last: 16, error: 0, score: 0)
  }

  func testCrossingNorthAndReversedStroke() {
    let model = pass(7, 25544)
    let marks = model.arc.points.map(SkyMark.init)
    let result = TraceMatcher.search(marks, at: 8, tolerance: 2, passes: [model], observed: 16)
    XCTAssertEqual(result.status, .single)
    XCTAssertEqual(result.hits.first?.id, 7)
    XCTAssertEqual(result.hits.first?.pass.arc.norad, 25544)
    XCTAssertTrue(result.strong)
    let reversed = TraceMatcher.search(marks.reversed(), at: 8, tolerance: 2, passes: [model])
    XCTAssertEqual(reversed.status, .absent)
    XCTAssertFalse(reversed.strong)
  }

  func testRejectsUnusableInputBeforeMatching() {
    let north = SkyMark(0, 40)
    func status(_ marks: [SkyMark], _ observed: Int? = nil) -> TraceResult.Status {
      TraceMatcher.search(marks, at: 8, tolerance: 120, passes: [], observed: observed).status
    }
    XCTAssertEqual(status([]), .empty)
    XCTAssertEqual(status([north, north]), .short)
    XCTAssertEqual(status([north, SkyMark(10, -1)]), .messy)
    XCTAssertEqual(status([north, SkyMark(.nan, 25)]), .messy)
    XCTAssertEqual(status([north, SkyMark(20, 30)], 2), .messy)
    XCTAssertEqual(status([north, SkyMark(20, 30)], 901), .messy)
    XCTAssertEqual(status([north, SkyMark(20, 30)]), .absent)
  }

  func testFormationMembersRemainDistinctEvenOnCoincidentTracks() {
    let models = [pass(3, 31698), pass(9, 36605, range: 900.1)]
    let raw = TraceMatcher.search(
      models[0].arc.points.map(SkyMark.init), at: 8, tolerance: 2, passes: models)
    let answers = TraceMatcher.answers(raw)
    XCTAssertEqual(answers.status, .ambiguous)
    XCTAssertEqual(answers.hits.map { $0.pass.arc.norad }, [31698, 36605])
    XCTAssertFalse(answers.strong)
  }

  func testEveryStationSampleMustBeWithinOneKilometre() {
    for id: Int32 in [25544, 48274] {
      let station = hit(pass(0, id))
      let close = hit(pass(1, 123, range: 900.99))
      let answers = TraceMatcher.grouped([close, station])
      XCTAssertEqual(answers.map(\.id), [0])
      XCTAssertEqual(answers.first?.companions, [1])
      for tick in 0...16 {
        let outside = hit(pass(1, 123, range: 900.99, miss: tick))
        XCTAssertEqual(TraceMatcher.grouped([station, outside]).count, 2, "Sample \(tick)")
      }
      XCTAssertEqual(TraceMatcher.grouped([station, hit(pass(1, 123, range: 901))]).count, 2)
    }
  }

  func testGroupingDoesNotBoostConfidence() {
    let hits = [hit(pass(0, 25544)), hit(pass(1, 123))]
    let raw = TraceResult(status: .ambiguous, hits: hits)
    let answers = TraceMatcher.answers(raw)
    XCTAssertEqual(answers.status, .single)
    XCTAssertFalse(answers.strong)
    XCTAssertEqual(raw.hits.count, 2)
  }
}
