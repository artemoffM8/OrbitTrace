import COrbit
import Foundation
import simd

/// A ground site in WGS84 latitude and longitude degrees, with elevation in metres.
public struct Station: Equatable {
  public let name: String
  public let lat, lon, meters: Double
  public let tz: String
  public init(_ name: String, _ lat: Double, _ lon: Double, _ meters: Double, _ tz: String) {
    self.name = name
    self.lat = lat
    self.lon = lon
    self.meters = meters
    self.tz = tz
  }
  public var zone: TimeZone { TimeZone(identifier: tz) ?? TimeZone(secondsFromGMT: 0)! }
  public static let sites = [
    Station("Chamonix", 45.924, 6.87, 1035, "Europe/Paris"),
    Station("Cape Town", -33.925, 18.424, 15, "Africa/Johannesburg"),
    Station("London", 51.507, -0.128, 25, "Europe/London"),
    Station("Los Angeles", 34.052, -118.244, 71, "America/Los_Angeles"),
    Station("Madrid", 40.417, -3.704, 660, "Europe/Madrid"),
    Station("New York", 40.713, -74.006, 10, "America/New_York"),
    Station("Paris", 48.857, 2.352, 35, "Europe/Paris"),
    Station("Reykjavík", 64.147, -21.943, 15, "Atlantic/Reykjavik"),
    Station("Rio de Janeiro", -22.907, -43.173, 10, "America/Sao_Paulo"),
    Station("San Francisco", 37.775, -122.419, 18, "America/Los_Angeles"),
    Station("Singapore", 1.29, 103.85, 15, "Asia/Singapore"),
    Station("Sydney", -33.869, 151.209, 32, "Australia/Sydney"),
    Station("Tokyo", 35.676, 139.65, 40, "Asia/Tokyo"),
  ]
}

/// A site position in kilometres and its local east, north and up basis.
public struct Observer {
  public let east, north, up, position: V3
  public init(_ s: Station) {
    let a = s.lat * degrees
    let b = s.lon * degrees
    east = V3(-sin(b), cos(b), 0)
    up = V3(cos(a) * cos(b), cos(a) * sin(b), sin(a))
    north = simd_cross(up, east)
    let e2 = 0.0066943799901413165
    let n = radiusKM / sqrt(1 - e2 * sin(a) * sin(a))
    position = (n + s.meters / 1000) * up - V3(0, 0, n * e2 * sin(a))
  }
  /// Projects an Earth-fixed state at the given Unix time into the local sky.
  public func sight(_ state: OState, _ utc: Double, _ tick: Int) -> Sight {
    let delta = state.fixed.vector - position
    let e = simd_dot(east, delta)
    let n = simd_dot(north, delta)
    let az = atan2(e, n) / degrees
    let alt = atan2(simd_dot(up, delta), hypot(e, n)) / degrees
    let sun = asin(min(1, max(-1, simd_dot(orbSun(utc).vector, up)))) / degrees
    return Sight(
      t: tick, az: az < 0 ? az + 360 : az, alt: alt, km: simd_length(delta), sun: sun,
      shadow: state.eclipse)
  }
}

/// The optical state of a sight given daylight, shadow and the local skyline.
public enum Visibility: String {
  case clear = "Optical window"
  case terrain = "Skyline"
  case low = "Low angle"
  case shadow = "Earth shadow"
  case day = "Bright sky"
}

/// A topocentric sample with angles in degrees, slant range in km and a second offset.
public struct Sight {
  public let t: Int
  public let az, alt, km, sun: Double
  public let shadow: Bool
  public init(t: Int, az: Double, alt: Double, km: Double, sun: Double, shadow: Bool) {
    self.t = t
    self.az = az
    self.alt = alt
    self.km = km
    self.sun = sun
    self.shadow = shadow
  }
  public func state(_ h: Skyline) -> Visibility {
    if sun > PassLimits.twilight { return .day }
    if shadow { return .shadow }
    if alt < h.floor { return .low }
    if alt < h.obstacle(az) { return .terrain }
    return .clear
  }
}

/// An elevation floor and 24 horizon heights spaced 15 degrees apart from north.
public struct Skyline: Equatable {
  public var floor: Double
  public var heights: [Double]
  public var label: String
  public init(
    floor: Double = 10, heights: [Double] = Array(repeating: 0, count: 24), label: String = "Open"
  ) {
    self.floor = floor
    self.heights = heights
    self.label = label
  }
  public func obstacle(_ az: Double) -> Double {
    let x =
      (az.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) / 15
    let i = Int(x) % 24
    return heights[i] + (heights[(i + 1) % 24] - heights[i]) * (x - Double(Int(x)))
  }
}
/// Retain per-second optical data, without retaining full orbital states.
public struct SightSeries: RandomAccessCollection {
  let full: [Sight]
  let compact: [OPacked]
  public var startIndex: Int { 0 }
  public var endIndex: Int { compact.isEmpty ? full.count : compact.count }
  public subscript(_ i: Int) -> Sight {
    if compact.isEmpty { return full[i] }
    let p = compact[i]
    return Sight(
      t: Int(p.tick), az: Double(p.az), alt: Double(p.alt), km: abs(Double(p.signedRange)),
      sun: Double(p.sun), shadow: p.signedRange < 0)
  }
}

/// A nonempty sequence of consecutive one-second sights for a single fleet entry.
public struct Arc {
  public let vehicle: Int
  public let points: SightSeries
  public let norad: Int32?
  public init(vehicle: Int, points: [Sight], norad: Int32? = nil) {
    self.norad = norad
    self.vehicle = vehicle
    self.points = SightSeries(full: points, compact: [])
  }
  init(vehicle: Int, packed: [OPacked], norad: Int32? = nil) {
    self.norad = norad
    self.vehicle = vehicle
    points = SightSeries(full: [], compact: packed)
  }
  public var id: Int { vehicle * 100000 + points[0].t }
  public var start: Int { points[0].t }
  public var end: Int { points[points.count - 1].t }
  /// Clamps the requested second to the available endpoints.
  public func at(_ t: Int) -> Sight { points[min(points.count - 1, max(0, t - start))] }
}

/// An uninterrupted optical window with its highest sample and inclusive endpoints.
public struct Interval {
  public let first, last, best: Sight
  public var seconds: Int { last.t - first.t + 1 }
}

/// A geometric arc with visible intervals selected by the local horizon mask.
public struct Overflight: Identifiable {
  public let arc: Arc
  public let spans: [Interval]
  public let lost: Int
  public let peak: Sight
  public let reason: Visibility
  public var id: Int { arc.id }
  public var best: Interval? { spans.max { $0.best.alt < $1.best.alt } }
  public var focus: Sight { best?.best ?? peak }
  public var total: Int { spans.reduce(0) { $0 + $1.seconds } }
  public var score: Double {
    best.map {
      $0.best.alt + min(PassLimits.maximumBonus, Double($0.seconds) / PassLimits.bonusSeconds)
    } ?? peak.alt - PassLimits.hiddenPenalty
  }
  public var start: Int { best?.first.t ?? arc.start }
  public var finish: Int { best?.last.t ?? arc.end }
  public init(_ track: Arc, _ mask: Skyline) {
    arc = track
    var regions = [Interval]()
    var removed = 0
    var first: Sight?
    var highest: Sight?
    var last: Sight?
    func flush() {
      if let a = first, let b = last, let p = highest {
        regions.append(Interval(first: a, last: b, best: p))
      }
      first = nil
      highest = nil
      last = nil
    }
    var top = track.points[0]
    for p in track.points {
      if p.alt > top.alt { top = p }
      let kind = p.state(mask)
      if kind == .terrain { removed += 1 }
      if kind == .clear {
        if first == nil { first = p }
        if highest == nil || p.alt > highest!.alt { highest = p }
        last = p
      } else if first != nil {
        flush()
      }
    }
    flush()
    spans = regions
    lost = removed
    peak = top
    reason = removed > 0 && regions.isEmpty ? .terrain : top.state(mask)
  }
}

/// Predicts above-horizon arcs during the fleet’s 24-hour time window.
public enum Planner {
  private static func packed(_ fleet: [Vehicle], _ eye: Observer) -> [Arc] {
    func vector(_ a: V3) -> OVector { OVector(x: a.x, y: a.y, z: a.z) }
    let station = OSite(
      position: vector(eye.position), east: vector(eye.east), north: vector(eye.north),
      up: vector(eye.up))
    let workers = min(PassLimits.workers, ProcessInfo.processInfo.activeProcessorCount)
    let lock = NSLock()
    var results = [Arc]()
    DispatchQueue.concurrentPerform(iterations: workers) { lane in
      let buffer = UnsafeMutablePointer<OPacked>.allocate(capacity: PassLimits.samples)
      defer { buffer.deallocate() }
      var partial = [Arc]()
      for i in stride(from: lane, to: fleet.count, by: workers) {
        let count = fleet[i].dynamics.scan(station, buffer)
        guard count > 1 else { continue }
        var start = 0
        for j in 1...count where j == count || buffer[j].tick != buffer[j - 1].tick + 1 {
          if j - start > 1 {
            let group = UnsafeBufferPointer(start: buffer.advanced(by: start), count: j - start)
            partial.append(Arc(vehicle: i, packed: Array(group), norad: fleet[i].id))
          }
          start = j
        }
      }
      lock.lock()
      results.append(contentsOf: partial)
      lock.unlock()
    }
    return results.sorted { ($0.start, $0.vehicle) < ($1.start, $1.vehicle) }
  }
  // At both ends of a 12 s bin we already have a propagated state.
  // A vertical margin retains passes grazing the geometric horizon.
  /// Builds arcs for a single observer. Keep the fleet order when looking up a hit.
  public static func tracks(_ fleet: [Vehicle], _ site: Station) -> [Arc] {
    let eye = Observer(site)
    if fleet.count > CatalogLimits.eagerFleet { return packed(fleet, eye) }
    var arcs = [Arc]()
    for (number, sat) in fleet.enumerated() {
      let states = sat.samples
      var part = [Sight]()
      func close() {
        if part.count > 1 { arcs.append(Arc(vehicle: number, points: part, norad: sat.id)) }
        part = []
      }
      func height(_ i: Int) -> Double { simd_dot(states[i].fixed.vector - eye.position, eye.up) }
      let d = Int(Vehicle.step)
      for t in stride(from: 0, through: Int(duration), by: d) {
        let i = sat.index(at: Double(t))
        // Even 12 seconds at 15 km/s cannot gain 200 km in the local vertical.
        if height(i) < PassLimits.horizonMargin {
          if !part.isEmpty { close() }
          continue
        }
        for s in t..<min(t + d, Int(duration) + 1) {
          guard let p = s == t ? states[i] : sat.dynamics.at(Double(s)),
            simd_dot(p.fixed.vector - eye.position, eye.up) >= 0
          else {
            if !part.isEmpty { close() }
            continue
          }
          part.append(eye.sight(p, sat.dynamics.origin + Double(s), s))
        }
      }
      close()
    }
    return arcs.sorted { $0.start < $1.start }
  }
}
