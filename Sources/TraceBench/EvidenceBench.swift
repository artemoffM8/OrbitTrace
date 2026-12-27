import Foundation
import OrbitTrace

/// Two distinct experiments: remove a physically absent pass before search,
/// or hide that same entry from a result computed on a broader catalog.
struct EvidenceBench {
  var lines = 0
  var first = 0
  var retained = 0
  var strong = 0
  var wrong = 0
  var ambiguous = 0
  var missing = 0
  var timedStrong = 0
  var timedWrong = 0
  var timedMissing = 0
  var hidden = 0
  var reversed = 0

  mutating func record(
    target: Int32, full: TraceResult, absent: TraceResult, reverse: TraceResult,
    mark: SkyMark, start: Int, audit: String? = nil
  ) {
    // Additional observation from a clock with ±2 s accuracy. The angular
    // tolerance is a separate 2.5° envelope for a noisy, unsmoothed endpoint.
    func check(_ r: TraceResult) -> Bool {
      r.checking(mark, at: start, within: 2, radiusDegrees: 2.5).strong
    }
    let correct = full.hits.first?.pass.arc.norad == target
    let filtered = full.filteringHits { $0.pass.arc.norad != target }
    let checked = check(full)
    let checkedAbsent = check(absent)
    lines += 1
    if correct { first += 1 }
    let found = full.hits.contains { $0.pass.arc.norad == target }
    if found { retained += 1 }
    if full.strong { strong += 1 }
    if full.strong && !correct { wrong += 1 }
    if full.status == .ambiguous { ambiguous += 1 }
    if absent.strong { missing += 1 }
    if checked { timedStrong += 1 }
    if checked && !correct { timedWrong += 1 }
    if checkedAbsent { timedMissing += 1 }
    if filtered.strong { hidden += 1 }
    if reverse.strong { reversed += 1 }
    if let audit, !found {
      print("omitted", audit, lines, "target", target, "status", full.status)
    }
    if let audit, absent.strong, let top = absent.hits.first, let norad = top.pass.arc.norad {
      let gap = full.hits.count > 1 ? full.hits[1].score - full.hits[0].score : Double.infinity
      print(
        "audit", audit, lines, "target", target, "alternative", norad,
        "full", full.status, "gap", gap, "remaining", absent.hits.count,
        "rms", top.error, "start", checkedAbsent ? "consistent" : "conflict")
    }
  }

  func report(_ label: String) {
    print(
      "evidence", label,
      [
        lines, first, retained, strong, wrong, ambiguous,
        missing, timedStrong, timedWrong, timedMissing, hidden, reversed,
      ])
  }
}
