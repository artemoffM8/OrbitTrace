import Foundation
import OrbitTrace
import XCTest

final class CatalogTests: XCTestCase {
  func testVisualMembershipRoundTripAndLegacyEncoding() throws {
    let url = try XCTUnwrap(Bundle.module.url(forResource: "Elements", withExtension: "json"))
    let raw = try Data(contentsOf: url)
    let rows = try JSONDecoder().decode([GP].self, from: raw)
    let legacy = try JSONEncoder().encode(rows)
    XCTAssertFalse(String(decoding: legacy, as: UTF8.self).contains("ORBIT_VISUAL"))
    let tagged = try JSONEncoder().encode(rows.map { $0.withVisualMembership(true) })
    let objects = try XCTUnwrap(JSONSerialization.jsonObject(with: tagged) as? [[String: Any]])
    XCTAssertEqual(objects.first?["ORBIT_VISUAL"] as? Bool, true)
    let plain = try Vehicle.read([legacy])
    let listed = try Vehicle.read([tagged])
    XCTAssertEqual(plain.map(\.id), listed.map(\.id))
    XCTAssertTrue(listed.allSatisfy(\.onVisualList))
    XCTAssertTrue(plain.allSatisfy { !$0.onVisualList })
    XCTAssertThrowsError(try Vehicle.read([raw, raw]))
  }

  func testCSVHeaderOrderAndQuotedName() throws {
    let header =
      "NORAD_CAT_ID,EPOCH,OBJECT_NAME,MEAN_MOTION,ECCENTRICITY,INCLINATION,RA_OF_ASC_NODE,ARG_OF_PERICENTER,MEAN_ANOMALY,BSTAR,MEAN_MOTION_DOT,MEAN_MOTION_DDOT"
    let record = "123,2026-12-25T02:00:00Z,\"MODEL, A\",15.2,0.001,53,80,40,0,0,0,0"
    let bytes = Data(("\u{FEFF}" + header + "\r\n" + record).utf8)
    let table = try GPTable.decode(bytes)
    XCTAssertEqual(table.first?.OBJECT_NAME, "MODEL, A")
    XCTAssertEqual(table.first?.NORAD_CAT_ID, 123)
    XCTAssertEqual(table.first?.MEAN_MOTION, 15.2)
    XCTAssertThrowsError(try GPTable.decode(Data((header + "\n\"broken").utf8)))
  }
}
