import COrbit
import Foundation
import simd

/// Length of the search window in seconds.
public let duration = 86400.0

/// WGS84 equatorial radius in kilometres.
public let radiusKM = 6378.137

/// Radians per degree.
public let degrees = Double.pi / 180

/// A three-component vector in the reference frame of its enclosing value.
public typealias V3 = SIMD3<Double>
extension OVector { public var vector: V3 { V3(x, y, z) } }

/// A rejected catalog or an orbit that cannot be propagated over the required interval.
public enum OrbitError: Error { case catalog, solution }

/// A general perturbations record using the CelesTrak JSON and OMM field names.
public struct GP: Codable {
  public let OBJECT_NAME: String?
  public let EPOCH: String
  public let NORAD_CAT_ID: Int32
  public let MEAN_MOTION, ECCENTRICITY, INCLINATION, RA_OF_ASC_NODE: Double
  public let ARG_OF_PERICENTER, MEAN_ANOMALY, BSTAR, MEAN_MOTION_DOT, MEAN_MOTION_DDOT: Double
  /// Optional cached Visual membership, independent of which feed provided the elements.
  public var ORBIT_VISUAL: Bool?
  public init(
    OBJECT_NAME: String?, EPOCH: String, NORAD_CAT_ID: Int32, MEAN_MOTION: Double,
    ECCENTRICITY: Double, INCLINATION: Double, RA_OF_ASC_NODE: Double,
    ARG_OF_PERICENTER: Double, MEAN_ANOMALY: Double, BSTAR: Double,
    MEAN_MOTION_DOT: Double, MEAN_MOTION_DDOT: Double, ORBIT_VISUAL: Bool? = nil
  ) {
    self.OBJECT_NAME = OBJECT_NAME
    self.EPOCH = EPOCH
    self.NORAD_CAT_ID = NORAD_CAT_ID
    self.MEAN_MOTION = MEAN_MOTION
    self.ECCENTRICITY = ECCENTRICITY
    self.INCLINATION = INCLINATION
    self.RA_OF_ASC_NODE = RA_OF_ASC_NODE
    self.ARG_OF_PERICENTER = ARG_OF_PERICENTER
    self.MEAN_ANOMALY = MEAN_ANOMALY
    self.BSTAR = BSTAR
    self.MEAN_MOTION_DOT = MEAN_MOTION_DOT
    self.MEAN_MOTION_DDOT = MEAN_MOTION_DDOT
    self.ORBIT_VISUAL = ORBIT_VISUAL
  }
  public func withVisualMembership(_ listed: Bool) -> GP {
    var row = self
    row.ORBIT_VISUAL = listed ? true : nil
    return row
  }
  public func elements(_ utc: ISO8601DateFormatter = ISO8601DateFormatter()) throws -> OElements {
    let raw = EPOCH.hasSuffix("Z") ? String(EPOCH.dropLast()) : EPOCH
    let parts = raw.split(separator: ".", omittingEmptySubsequences: false)
    guard (1...2).contains(parts.count), parts[0].count == 19,
      let date = utc.date(from: String(parts[0]) + "Z"),
      utc.string(from: date) == String(parts[0]) + "Z"
    else { throw OrbitError.catalog }
    var fraction = 0.0
    if parts.count > 1 {
      guard (1...9).contains(parts[1].count), parts[1].allSatisfy({ $0.isASCII && $0.isNumber }),
        let digits = Double("0." + parts[1])
      else { throw OrbitError.catalog }
      fraction = digits
    }
    return OElements(
      catalog: NORAD_CAT_ID, epochUTC: date.timeIntervalSince1970 + fraction,
      revPerDay: MEAN_MOTION, eccentricity: ECCENTRICITY, inclination: INCLINATION,
      ascendingNode: RA_OF_ASC_NODE, pericenter: ARG_OF_PERICENTER,
      anomaly: MEAN_ANOMALY, bstar: BSTAR, meanDot: MEAN_MOTION_DOT, meanDDot: MEAN_MOTION_DDOT)
  }
}

/// A catalog object with a NORAD ID and a propagator aligned to the fleet origin.
public struct Vehicle: Identifiable {
  public let id: Int32
  public let name, detail: String
  public let source: GP
  public let dynamics: Propagator
  public var samples: [OState] { dynamics.samples }
  public var period: Double { 86400 / source.MEAN_MOTION }
  public var onVisualList: Bool { source.ORBIT_VISUAL == true }
  public func withVisualMembership(_ listed: Bool) -> Vehicle {
    Vehicle(
      id: id, name: name, detail: detail, source: source.withVisualMembership(listed),
      dynamics: dynamics)
  }
  public static let limit = CatalogLimits.vehicles
  public static let step = CatalogLimits.sampleStep
  public static let pad = CatalogLimits.padding
  /// Reads a local GP JSON snapshot without network access.
  public static func load(from url: URL) throws -> [Vehicle] {
    return try read([Data(contentsOf: url)])
  }
  /// Loads one or more JSON records or arrays and establishes a common time origin.
  public static func read(_ files: [Data]) throws -> [Vehicle] {
    guard CatalogLimits.jsonFiles.contains(files.count),
      files.allSatisfy({ $0.count <= CatalogLimits.jsonBytes })
    else {
      throw OrbitError.catalog
    }
    var rows = [GP]()
    for bytes in files {
      let decoder = JSONDecoder()
      if let arr = try? decoder.decode([GP].self, from: bytes) {
        rows += arr
      } else {
        rows.append(try decoder.decode(GP.self, from: bytes))
      }
    }
    let specs: [(Int32, String, String)] = [
      (20580, "Hubble", "Space telescope"),
      (25544, "ISS", "Space station"),
      (27424, "Aqua", "Earth observation"),
      (48274, "Tiangong", "Space station"),
    ]
    guard (1...limit).contains(rows.count) else { throw OrbitError.catalog }
    let input = rows
    let ids = Set(specs.map { $0.0 })
    // Keep stable shortcuts for the original four. Never silently omit a record.
    let others: [(Int32, String, String)] = rows.filter { !ids.contains($0.NORAD_CAT_ID) }.map {
      row in
      let id = row.NORAD_CAT_ID
      let safe = (row.OBJECT_NAME ?? "").prefix(48).prefix(while: { $0 != "(" })
        .split(separator: " ", omittingEmptySubsequences: false)
        .map { token in
          // Preserve only the standalone catalog designation, including R/B(2).
          if token == "R/B" { return "R/B" }
          return String(
            token.filter { $0.isASCII && ($0.isLetter || $0.isNumber || "-_".contains($0)) })
        }.joined(separator: " ").trimmingCharacters(in: .whitespaces)
      let label: String
      if safe.isEmpty {
        label = "NORAD \(id)"
      } else if safe.count > 22 && safe.hasSuffix(" R/B") {
        label = String(safe.prefix(18)) + " R/B"
      } else {
        label = String(safe.prefix(22))
      }
      return (id, label, "NORAD \(id)")
    }
    let utc = ISO8601DateFormatter()
    var records = [Int32: (GP, OElements)]()
    for row in input {
      guard records[row.NORAD_CAT_ID] == nil else { throw OrbitError.catalog }
      records[row.NORAD_CAT_ID] = (row, try row.elements(utc))
    }
    let epochs = records.values.map { $0.1.epochUTC }
    guard let earliest = epochs.min(), let latest = epochs.max() else { throw OrbitError.catalog }
    let wide = rows.count > CatalogLimits.eagerFleet
    // Legacy fixtures have a one-day symmetric envelope. The larger LEO
    // sets instead cover a full civil replay around the newest GP epoch.
    let origin =
      wide
      ? floor(latest / 3600) * 3600 - CatalogLimits.leadTime : floor(earliest / 3600) * 3600 - pad
    let bound = wide ? 2 * duration : duration
    guard latest - earliest <= CatalogLimits.epochSpread, latest - origin + pad <= bound,
      origin + duration + pad - earliest <= bound
    else { throw OrbitError.catalog }
    return try (specs + others).filter { records[$0.0] != nil }.map { spec in
      guard let (data, e) = records[spec.0] else { throw OrbitError.catalog }
      if wide {
        guard e.revPerDay > CatalogLimits.revolutions.lowerBound,
          e.revPerDay < CatalogLimits.revolutions.upperBound,
          e.eccentricity < CatalogLimits.eccentricity,
          abs(e.bstar) < CatalogLimits.drag, abs(e.meanDot) < CatalogLimits.derivative,
          abs(e.meanDDot) < CatalogLimits.derivative
        else { throw OrbitError.catalog }
      }
      let engine = try Propagator(e, origin: origin, wide: wide)
      guard [-pad, 0, duration / 2, duration, duration + pad].allSatisfy({ engine.at($0) != nil })
      else { throw OrbitError.solution }
      if !wide { try engine.prefill() }
      return Vehicle(id: spec.0, name: spec.1, detail: spec.2, source: data, dynamics: engine)
    }
  }
  public func index(at tick: Double) -> Int {
    min(
      Int((duration + Self.pad * 2) / Self.step),
      max(0, Int(((tick + Self.pad) / Self.step).rounded())))
  }
  public func range(at tick: Double) -> ClosedRange<Int> {
    index(at: tick - period / 2)...index(at: tick + period / 2)
  }
}

/// Computes SGP4 states at second offsets from a shared UTC origin.
public final class Propagator {
  private let object: OpaquePointer
  /// Fleet origin and element epoch as Unix timestamps in seconds.
  public let origin, epoch: Double
  private let key = NSUUID()
  private var resident: [OState]?
  private final class Buffer {
    let values: [OState]
    init(_ states: [OState]) { values = states }
  }
  private static let cache: NSCache<NSUUID, Buffer> = {
    let c = NSCache<NSUUID, Buffer>()
    c.countLimit = CatalogLimits.cachedSeries
    return c
  }()
  init(_ e: OElements, origin: Double, wide: Bool) throws {
    self.origin = origin
    epoch = e.epochUTC
    guard let o = wide ? orbCreateWide(e) : orbCreate(e) else { throw OrbitError.catalog }
    object = o
  }
  private func series() throws -> [OState] {
    try stride(from: -Vehicle.pad, through: duration + Vehicle.pad, by: Vehicle.step).map { tick in
      guard let state = at(tick) else { throw OrbitError.solution }
      return state
    }
  }
  func prefill() throws { resident = try series() }
  public var samples: [OState] {
    if let values = resident ?? Self.cache.object(forKey: key)?.values { return values }
    guard let states = try? series() else { return [] }
    Self.cache.setObject(Buffer(states), forKey: key)
    return states
  }
  func scan(_ view: OSite, _ buffer: UnsafeMutablePointer<OPacked>) -> Int {
    Int(orbScan(object, origin, view, buffer, Int32(PassLimits.samples)))
  }
  deinit { orbFree(object) }
  /// Returns the orbital state, or nil outside the supported propagation interval.
  public func at(_ second: Double) -> OState? {
    var output = OState()
    return orbState(object, origin + second, &output) ? output : nil
  }
}
