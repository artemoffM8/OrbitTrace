import Foundation

/// CelesTrak's CSV uses OMM field names. Decode by header, never by column
/// position. Quote escaping, UTF-8 BOM, CSV/CRLF and a final row without a
/// newline are supported. Bound memory before making strings from input.
public enum GPTable {
  public static let maximum = CatalogLimits.csvBytes
  /// A CSV size limit violation or a structurally invalid table.
  public enum Fault: Error { case size, invalid }
  private static let bom: [UInt8] = [239, 187, 191]
  public static func isJSON(_ raw: Data) -> Bool {
    let start = raw.starts(with: bom) ? 3 : 0
    let first = raw.dropFirst(start).first { ![9, 10, 13, 32].contains($0) }
    return first == 91 || first == 123
  }
  private struct Reader {
    let bytes: [UInt8]
    var offset = 0
    init(_ data: Data) {
      bytes = Array(data)
      if data.starts(with: bom) { offset = 3 }
    }
    mutating func record() throws -> [String]? {
      while offset < bytes.count && (bytes[offset] == 10 || bytes[offset] == 13) { offset += 1 }
      guard offset < bytes.count else { return nil }
      var fields = [String]()
      repeat {
        guard fields.count < CatalogLimits.csvFields else { throw Fault.invalid }
        var content = [UInt8]()
        if offset < bytes.count && bytes[offset] == 34 {
          offset += 1
          while true {
            guard offset < bytes.count else { throw Fault.invalid }
            let ch = bytes[offset]
            offset += 1
            if ch == 34 {
              if offset == bytes.count || bytes[offset] != 34 { break }
              offset += 1
            }
            guard content.count < CatalogLimits.fieldBytes, ch != 0 else { throw Fault.invalid }
            content.append(ch)
          }
          while offset < bytes.count && (bytes[offset] == 32 || bytes[offset] == 9) { offset += 1 }
        } else {
          let start = offset
          while offset < bytes.count {
            let ch = bytes[offset]
            if ch == 44 || ch == 13 || ch == 10 { break }
            guard ch != 34, ch != 0, offset - start < CatalogLimits.fieldBytes else {
              throw Fault.invalid
            }
            offset += 1
          }
          content = Array(bytes[start..<offset])
        }
        guard let decoded = String(bytes: content, encoding: .utf8) else { throw Fault.invalid }
        fields.append(decoded.trimmingCharacters(in: .whitespaces))
        if offset == bytes.count { return fields }
        let delimiter = bytes[offset]
        offset += 1
        if delimiter == 10 || delimiter == 13 { return fields }
        guard delimiter == 44 else { throw Fault.invalid }
      } while true
    }
  }
  /// Decodes a CelesTrak GP CSV table by column name, skipping invalid numeric rows.
  public static func decode(_ raw: Data) throws -> [GP] {
    guard !raw.isEmpty, raw.count <= maximum else { throw Fault.size }
    var reader = Reader(raw)
    guard let header = try reader.record()?.map({ $0.uppercased() }),
      !header.contains(""), Set(header).count == header.count
    else { throw Fault.invalid }
    let required = [
      "OBJECT_NAME", "EPOCH", "NORAD_CAT_ID", "MEAN_MOTION", "ECCENTRICITY", "INCLINATION",
      "RA_OF_ASC_NODE", "ARG_OF_PERICENTER", "MEAN_ANOMALY", "BSTAR", "MEAN_MOTION_DOT",
      "MEAN_MOTION_DDOT",
    ]
    let keys = try required.map { field -> Int in
      guard let index = header.firstIndex(of: field) else { throw Fault.invalid }
      return index
    }
    var records = [GP]()
    var count = 0
    while let row = try reader.record() {
      count += 1
      if count % 512 == 0 { try Task.checkCancellation() }
      guard count <= CatalogLimits.recordCount, row.count == header.count else {
        throw Fault.invalid
      }
      let name = row[keys[0]]
      let epoch = row[keys[1]]
      let number = row[keys[2]]
      guard !name.isEmpty, name.utf8.count <= CatalogLimits.nameBytes,
        name.rangeOfCharacter(from: .controlCharacters) == nil,
        number.utf8.allSatisfy({ (48...57).contains($0) }),
        let id = Int32(number), (1...999_999_999).contains(id)
      else { continue }
      let values = keys.dropFirst(3).compactMap { Double(row[$0]) }
      guard values.count == 9, values.allSatisfy({ $0.isFinite }) else { continue }
      records.append(
        GP(
          OBJECT_NAME: name, EPOCH: epoch, NORAD_CAT_ID: id, MEAN_MOTION: values[0],
          ECCENTRICITY: values[1], INCLINATION: values[2], RA_OF_ASC_NODE: values[3],
          ARG_OF_PERICENTER: values[4],
          MEAN_ANOMALY: values[5], BSTAR: values[6], MEAN_MOTION_DOT: values[7],
          MEAN_MOTION_DDOT: values[8]))
    }
    guard !records.isEmpty else { throw Fault.invalid }
    return records
  }
}
