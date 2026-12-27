import Foundation
import OrbitTrace
import XCTest

final class SkyfieldTests: XCTestCase {
  func testTopocentricSamples() throws {
    let url = try XCTUnwrap(Bundle.module.url(forResource: "Elements", withExtension: "json"))
    let fleet = try Vehicle.load(from: url)
    let origin = try XCTUnwrap(fleet.first).dynamics.origin
    let epoch = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-25T02:00:00Z"))
    XCTAssertEqual(origin, epoch.timeIntervalSince1970)
    // Skyfield 1.55, WGS84, built-in time scales, no atmospheric refraction.
    // Station, NORAD ID, UTC offset in seconds, elevation, azimuth and slant range.
    let samples: [(String, Int32, Int, Double, Double, Double)] = [
      ("Chamonix", 25544, 16257, 82.3092505093, 27.2882340118, 421.3438174367),
      ("Sydney", 25544, 30530, 83.2760570936, 319.4183857934, 433.7624157782),
      ("Tokyo", 48274, 24510, 86.6072599099, 18.1767230116, 387.6340854209),
      ("Singapore", 20580, 38783, 46.1802421311, 290.913615816, 625.5543778072),
      ("Rio de Janeiro", 27424, 16485, 87.8187870642, 287.4060164647, 695.3517050535),
      ("London", 25544, 16152, 52.2336154476, 201.8020791566, 521.5971169555),
    ]
    var elevationError = 0.0
    var azimuthError = 0.0
    var rangeError = 0.0
    for (name, id, tick, elevation, azimuth, km) in samples {
      let site = try XCTUnwrap(Station.sites.first { $0.name == name })
      let vehicle = try XCTUnwrap(fleet.first { $0.id == id })
      let state = try XCTUnwrap(vehicle.dynamics.at(Double(tick)))
      let sight = Observer(site).sight(state, origin + Double(tick), tick)
      elevationError = max(elevationError, abs(elevation - sight.alt))
      azimuthError = max(azimuthError, abs(azimuth - sight.az))
      rangeError = max(rangeError, abs(km - sight.km))
    }
    print(
      "Skyfield max errors (elevation deg, azimuth deg, range km)", elevationError, azimuthError,
      rangeError)
    XCTAssertLessThan(elevationError, 0.05)
    XCTAssertLessThan(azimuthError, 0.5)
    XCTAssertLessThan(rangeError, 0.1)
  }
}
