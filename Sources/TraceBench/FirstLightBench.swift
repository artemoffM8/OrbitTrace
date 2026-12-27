import Foundation
import OrbitTrace

// Deterministic stress fixture. Uses the same SGP4 model as the product.
// This measures matcher behaviour with simulated strokes, not field accuracy.
@main struct Benchmark {
  static func main() throws {
    let fleet = try Vehicle.load(
      from: Bundle.module.url(forResource: "FirstLight", withExtension: "json")!)
    let extra = CommandLine.arguments.contains("--other-sites")
    let origin = fleet[0].dynamics.origin
    for siteIndex in (extra ? [1, 5, 12] : [0]) {
      let site = Station.sites[siteIndex]
      print(site.name)
      let arcs = Planner.tracks(fleet, site)
      let passes = arcs.map { Overflight($0, Skyline()) }
      print("GP", fleet.count, arcs.count, passes.filter { !$0.spans.isEmpty }.count)
      if !extra {
        for i in [0, 1, 2, 3, 121, 973, 1525, fleet.firstIndex(where: { $0.id > 99999 })!] {
          let parts = arcs.filter { $0.vehicle == i }
          let eye = Observer(site)
          var dif = 0.0
          var count = 0
          for s in 0...86400 {
            let state = fleet[i].dynamics.at(Double(s))!
            let p = eye.sight(state, origin + Double(s), s)
            if let arc = parts.first(where: { $0.start <= s && s <= $0.end }) {
              let a = arc.at(s)
              precondition(p.alt >= 0 && a.shadow == p.shadow && abs(a.km - p.km) < 0.001)
              dif = max(dif, SkyMark.angle(SkyMark(a).ray, SkyMark(p).ray))
              count += 1
            } else {
              precondition(p.alt < 0)
            }
          }
          precondition(dif < 0.00002)
          print("check", fleet[i].name, count, dif)
        }
      }
      let optical = passes.filter { !$0.spans.isEmpty }
      var evidence = EvidenceBench()
      var n = 0
      var counts = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
      var costs = [Double]()
      for p in optical {
        guard let w = p.best, w.seconds > 120 else { continue }
        let t = w.first.t + w.seconds / 2
        let half = extra ? 42 : 50
        let a = SkyMark(p.arc.at(t - half))
        let b = SkyMark(p.arc.at(t + half))
        guard SkyMark.angle(a.ray, b.ray) > 12, abs(HorizonViewport.delta(a.az - b.az)) < 115 else {
          continue
        }
        var hand = [SkyMark]()
        for i in 0...10 {
          let s = p.arc.at(t - half + i * i * half / 50)
          let d = Double(i + p.arc.vehicle) + (extra ? 4.1 : 0)
          hand.append(SkyMark(s.az + 1.6 * sin(d), s.alt + 1.3 * cos(d * 0.7)))
        }
        n += 1
        let shift = extra ? 23 : 37
        let at = t + (n % 2 == 0 ? shift : -shift)
        let local = optical.filter { $0.arc.start <= at + 120 && $0.arc.end >= at - 120 }
        let begin = ProcessInfo.processInfo.systemUptime
        let timed = TraceMatcher.search(hand, at: at, tolerance: 120, passes: optical, observed: 90)
        costs.append((ProcessInfo.processInfo.systemUptime - begin) * 1000)
        let auto = TraceMatcher.search(hand, at: at, tolerance: 120, passes: local)
        let out = local.filter { $0.arc.vehicle != p.arc.vehicle }
        let disabled = TraceMatcher.search(hand, at: at, tolerance: 120, passes: out, observed: 90)
        let missingAuto = TraceMatcher.search(hand, at: at, tolerance: 120, passes: out)
        let rev = TraceMatcher.search(
          hand.reversed(), at: at, tolerance: 120, passes: local, observed: 90)
        if !extra {
          // Simulate a separate start clock with errors cycling from −2 to +2 s.
          // Neither the target ID nor the true midpoint is passed to the veto.
          evidence.record(
            target: fleet[p.arc.vehicle].id, full: timed, absent: disabled, reverse: rev,
            mark: hand[0], start: t - half + n % 5 - 2,
            audit: CommandLine.arguments.contains("--audit") ? "FirstLight" : nil)
        }
        let flags = [
          auto.hits.first?.id == p.arc.vehicle, timed.hits.first?.id == p.arc.vehicle, timed.strong,
          timed.strong && timed.hits.first?.id != p.arc.vehicle,
          timed.hits.contains { $0.id == p.arc.vehicle }, timed.status == .ambiguous,
          missingAuto.status == .single, disabled.status == .single, disabled.strong, rev.strong,
          auto.strong, auto.strong && auto.hits.first?.id != p.arc.vehicle,
        ]
        for (i, b) in flags.enumerated() where b { counts[i] += 1 }
      }
      if !extra {
        precondition(
          n == 1295 && counts[1] >= 1250 && counts[2] > 500 && counts[3] == 0 && counts[4] == n)
        precondition(counts[8] <= 20 && counts[9] == 0 && counts[11] == 0)
      }
      print(
        "results auto,timed,strong,wrong,retained,ambiguous,missing raw,missing timed,missing strong,reversed strong,autoStrong,autoWrong",
        n, counts, "p95(ms)", costs.sorted()[n * 95 / 100])
      if !extra {
        print(
          "evidence columns: lines, first, retained, strong, wrong, ambiguous, missing, checked, checkedWrong, checkedMissing, hidden, reversed"
        )
        evidence.report("FirstLight")
      }
    }
    if !extra { try HoldoutBench.run(excluding: Set(fleet.map(\.id))) }
  }
}
