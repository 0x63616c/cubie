import Foundation

struct ColorReader {
    private var counts = [Int](repeating: 0, count: 6)
    private var unclipped = [Int](repeating: 0, count: 6)
    private var highlights = 0
    private var clipped = 0
    private var dark = 0
    private var total = 0

    static func classify(_ rgb: SIMD3<Double>) -> Face {
        let hi = rgb.max(), lo = rgb.min()
        let delta = hi - lo
        // Under tungsten light a neutral surface has a warm cast. Unlike
        // yellow, its green channel is midway between red and blue.
        if rgb.x == hi, rgb.z == lo, lo >= 0.54*hi, rgb.y >= 0.74*hi,
           rgb.x-rgb.y >= 0.27*delta { return .down }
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
        case 11..<33: return .left
        case 33..<84: return .up
        case 84..<174: return .back
        case 174..<290: return .front
        default: return .right
        }
    }

    mutating func add(_ pixel: SIMD3<Double>) {
        total += 1
        guard pixel.max() >= 45 else { dark += 1; return }
        if pixel.min() >= 250 { clipped += 1 }
        let color = Self.classify(pixel)
        counts[color.rawValue] += 1
        if pixel.max() < 250 { unclipped[color.rawValue] += 1 }
        if color == .down && pixel.max() >= 244 && pixel.min() >= 218 { highlights += 1 }
    }

    var mostlyReflection: Bool { highlights * 2 > total }
    var blownOut: Bool { total > 0 && clipped * 2 > total }
    var hasWhiteSurface: Bool { total > 0 && (counts[Face.down.rawValue] - highlights) * 5 >= total }
    var darkPrint: Bool { dark * 10 >= total }
    var hasPigment: Bool {
        let colored = total - dark - counts[Face.down.rawValue]
        return total > 0 && colored * 3 >= total
    }

    // A white highlight surrounded by one strong pigment is a reflection.
    // Require a substantial colored rim so a small logo cannot recolor a cap.
    var rimPigment: Face? {
        guard hasPigment else { return nil }
        let colored = counts.indices.filter { $0 != Face.down.rawValue }
        // Flash can clip just one channel, shifting orange toward yellow.
        // Prefer pixels with their full hue when enough of the rim survives.
        let preserved = colored.map { unclipped[$0] }.reduce(0,+)
        let samples = preserved * 4 >= total ? unclipped : counts
        let votes = colored.map { samples[$0] }.reduce(0,+)
        guard let best = colored.max(by: { samples[$0] < samples[$1] }),
              samples[best] * 10 >= votes * 9 else { return nil }
        return Face(rawValue: best)
    }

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
