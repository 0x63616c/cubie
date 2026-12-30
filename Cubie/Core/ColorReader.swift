import Foundation

struct ColorReader {
    private var counts = [Int](repeating: 0, count: 6)
    private var highlights = 0
    private var total = 0

    static func classify(_ rgb: SIMD3<Double>) -> Face {
        let hi = rgb.max(), lo = rgb.min()
        let delta = hi - lo
        if delta < 0.23 * hi || delta == 0 {
            // Flash can clip both red and green on yellow. A remaining blue
            // deficit still distinguishes it from a neutral or warm white.
            let rg = min(rgb.x, rgb.y)
            if rg >= 160, abs(rgb.x-rgb.y) < 0.07*hi,
               rg-rgb.z > (rg >= 245 ? 0.12 : 0.16)*hi { return .up }
            return .down
        }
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

    mutating func add(_ pixel: SIMD3<Double>) {
        total += 1
        guard pixel.max() >= 45 else { return }
        let color = Self.classify(pixel)
        counts[color.rawValue] += 1
        if color == .down && pixel.max() >= 244 && pixel.min() >= 218 { highlights += 1 }
    }

    var mostlyReflection: Bool { highlights * 2 > total }

    var result: (color: Face, confident: Bool) {
        // Ignore white reflections only if enough of the sticker still has
        // a consistent pigment. A white sticker with a small logo stays white.
        let white = Face.down.rawValue
        let strongest = counts.indices.filter { $0 != white }.max { counts[$0] < counts[$1] }!
        let exclude = counts[strongest]*5 >= total ? highlights : 0
        let winner = counts[strongest] > counts[white] - exclude ? strongest : white
        let votes = counts[winner] - (winner == white ? exclude : 0)
        return (Face(rawValue: winner)!, votes > 0 && votes*10 >= (total-exclude)*7)
    }
}
