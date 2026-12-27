import Foundation
import OrbitTrace

/// Frozen Skyfield inputs. Neither selection nor generation calls the matcher.
enum HoldoutBench {
  struct Site: Decodable {
    let name: String
    let lat, lon, meters: Double
    let cases: [Stroke]
  }

  struct Stroke: Decodable {
    let target: Int32
    let midpoint, duration, start: Int
    let marks: [[Double]]
  }

  static func run(excluding developmentIDs: Set<Int32>) throws {
    func url(_ name: String) -> URL {
      Bundle.module.url(forResource: name, withExtension: "json")!
    }
    let fleet = try Vehicle.load(from: url("HoldoutGP"))
    let ids = Set(fleet.map(\.id))
    precondition(ids.count == 1536 && ids.isDisjoint(with: developmentIDs))
    let origin = Int(fleet[0].dynamics.origin)
    let sites = try JSONDecoder().decode([Site].self, from: Data(contentsOf: url("HoldoutLines")))
    for fixture in sites {
      let site = Station(fixture.name, fixture.lat, fixture.lon, fixture.meters, "UTC")
      let passes = Planner.tracks(fleet, site).map { Overflight($0, Skyline()) }
        .filter { !$0.spans.isEmpty }
      var results = EvidenceBench()
      for line in fixture.cases {
        precondition(ids.contains(line.target) && !line.marks.isEmpty)
        let hand = line.marks.map { SkyMark($0[0], $0[1]) }
        let tick = line.midpoint - origin
        let absent = passes.filter { $0.arc.norad != line.target }
        func search(_ marks: [SkyMark], _ candidates: [Overflight]) -> TraceResult {
          TraceMatcher.search(
            marks, at: tick, tolerance: 120, passes: candidates, observed: line.duration)
        }
        let full = search(hand, passes)
        let removed = search(hand, absent)
        precondition(removed.hits.allSatisfy { $0.pass.arc.norad != line.target })
        results.record(
          target: line.target, full: full, absent: removed,
          reverse: search(hand.reversed(), passes), mark: hand[0], start: line.start - origin,
          audit: CommandLine.arguments.contains("--audit") ? fixture.name : nil)
      }
      results.report(fixture.name)
    }
  }
}
