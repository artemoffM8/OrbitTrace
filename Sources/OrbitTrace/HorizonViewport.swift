import Foundation

/// Wraps azimuth angles in degrees across the north meridian.
public enum HorizonViewport {
  /// Returns the signed angular difference in the half-open interval [−180°, 180°).
  public static func delta(_ degrees: Double) -> Double {
    let a = degrees.truncatingRemainder(dividingBy: 360)
    return a < -180 ? a + 360 : (a >= 180 ? a - 360 : a)
  }
  /// Wraps a bearing to the half-open interval [0°, 360°).
  public static func bearing(_ value: Double) -> Double {
    let a = value.truncatingRemainder(dividingBy: 360)
    return a < 0 ? a + 360 : a
  }
}
