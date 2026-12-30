import Foundation

/// Use hue for saturated surfaces, and a saturation threshold for white.
struct ColorReader {
    static func classify(_ rgb: SIMD3<Double>) -> Face {
        let hi = rgb.max(), lo = rgb.min()
        let delta = hi - lo
        if delta < 0.23 * hi || hi == 0 || delta == 0 { return .down }
        var hue: Double
        if hi == rgb.x { hue = (rgb.y - rgb.z) / delta }
        else if hi == rgb.y { hue = 2 + (rgb.z - rgb.x) / delta }
        else { hue = 4 + (rgb.x - rgb.y) / delta }
        hue = (hue * 60 + 360).truncatingRemainder(dividingBy: 360)
        switch hue {
        case 13..<40: return .left
        case 40..<84: return .up
        case 84..<174: return .back
        case 174..<290: return .front
        default: return .right
        }
    }
}
