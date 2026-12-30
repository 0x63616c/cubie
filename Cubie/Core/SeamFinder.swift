import Foundation

/// Find the two pairs of internal seams even when adjacent stickers look like
/// a single patch. All distances here are in pixels of the downsampled image.
struct SeamFinder {
    private struct Edge {
        let position: SamplePoint
        let weight: Double
    }
    private struct Pair {
        let midpoint: Double
        let spacing: Double
        let strength: Double
    }
    private struct Axis {
        let normal: SamplePoint
        let pairs: [Pair]
    }
    private struct Lattice {
        var center: SamplePoint
        var column: SamplePoint
        var row: SamplePoint

        func at(_ x: Double, _ y: Double) -> SamplePoint {
            center + column * x + row * y
        }
        func grid(size: Double) -> FaceGrid {
            FaceGrid(corners: [at(-1,-1), at(1,-1), at(1,1), at(-1,1)].map { $0 / size })
        }
    }

    private let size: Int
    private let contrast: [Double]
    private let edges: [Edge]
    private let rgba: [UInt8]

    init(_ frame: FaceFinder) {
        let n = frame.size
        size = n
        var strength = [Double](repeating: 0, count: n*n)
        var votes = [Edge]()
        // Look for a narrow dark valley or a change of pigment. Normalize
        // locally so a seam in shadow can compete with a bright background.
        let image = frame.rgba
        rgba = image
        let r = max(2, n/90)
        for y in r..<(n-r) {
            for x in r..<(n-r) {
                let index = y*n+x
                let i = 4*index
                let value = max(image[i],image[i+1],image[i+2])
                var peak = 0
                var gradient = 0
                for d in [4*r,4*r*n] {
                    let a = i-d, b = i+d
                    let left = max(image[a],image[a+1],image[a+2])
                    let right = max(image[b],image[b+1],image[b+2])
                    let dip = Int(min(left,right)) - Int(value)
                    peak = max(peak, dip)
                    for c in 0..<3 {
                        gradient = max(gradient, abs(Int(image[a+c]) - Int(image[b+c])))
                    }
                }
                let scale = Double(max(75,Int(value)+peak))
                let signal = max(Double(peak)*1.9, Double(gradient)*0.64) / scale
                let weight = max(0, min(1, (signal - 0.035) * 8))
                strength[index] = weight
                if weight > 0.16 {
                    votes.append(Edge(position: SamplePoint(Double(x),Double(y)), weight: weight))
                }
            }
        }
        contrast = strength
        edges = votes
    }

    // Project the edge pixels onto each potential normal. Peaks give line
    // offsets. Prefer pairs that predict another edge one cell beyond them.
    private func axis(_ degrees: Int, near hint: SamplePoint?) -> Axis {
        let radians = Double(degrees) * .pi/180
        let normal = SamplePoint(cos(radians),sin(radians))
        let offset = size*2
        var bins = [Double](repeating: 0, count: size*4)
        for point in edges {
            let location = Int((normal * point.position).sum().rounded()) + offset
            bins[location] += point.weight
        }
        var smooth = bins
        let pad = max(1, size/120)
        for i in pad..<(bins.count-pad) {
            var sum = 0.0
            for j in (i-pad)...(i+pad) { sum += bins[j] }
            smooth[i] = sum / Double(2*pad+1)
        }
        var peaks = [Int]()
        for i in 1..<(smooth.count-1) where smooth[i] > Double(size)*0.065 &&
            smooth[i] > smooth[i-1] && smooth[i] >= smooth[i+1] {
            peaks.append(i)
        }
        peaks.sort { smooth[$0] > smooth[$1] }
        let strongest = peaks.prefix(14)
        let target = hint.map { ($0 * normal).sum() }
        var pairs = [Pair]()
        for a in strongest {
            for b in strongest where b-a >= size/15 && b-a <= size*37/100 {
                let gap = b-a
                let mid = Double(a+b)*0.5 - Double(offset)
                if let target, abs(target-mid) > Double(gap)*0.62 { continue }
                let inside = min(smooth[a],smooth[b]) + (smooth[a]+smooth[b])*0.3
                let outside = smooth[a-gap] + smooth[b+gap]
                let strength = inside + outside*0.36 - smooth[(a+b)/2]*0.46
                pairs.append(Pair(midpoint: mid, spacing: Double(gap), strength: strength))
            }
        }
        pairs.sort { $0.strength > $1.strength }
        return Axis(normal: normal, pairs: Array(pairs.prefix(hint == nil ? 5 : 8)))
    }

    private func value(_ p: SamplePoint) -> Double {
        let x = Int(p.x.rounded()), y = Int(p.y.rounded())
        guard x >= 0, x < size, y >= 0, y < size else { return 0 }
        return contrast[y*size+x]
    }

    // On a light plastic cube the four interior joints form a distinctive
    // square of small dark gaps. Favor grids with gaps at those intersections,
    // especially if a bright seam or the background suggests an extra row.
    private func junctionSupport(_ lattice: Lattice) -> Double {
        func light(_ p: SamplePoint) -> Double {
            let x = Int(p.x.rounded()), y = Int(p.y.rounded())
            let i = 4*(y*size+x)
            return Double(max(rgba[i],rgba[i+1],rgba[i+2]))
        }
        var support = 0.0
        for x in [-0.5,0.5] {
            for y in [-0.5,0.5] {
                let intersection = lattice.at(x,y)
                let dx = lattice.column * 0.085, dy = lattice.row * 0.085
                var minimum = 255.0
                for a in -1...1 {
                    for b in -1...1 {
                        minimum = min(minimum, light(intersection + dx*Double(a) + dy*Double(b)))
                    }
                }
                let surrounding = (light(intersection + dx*3) + light(intersection - dx*3) +
                                   light(intersection + dy*3) + light(intersection - dy*3))*0.25
                support += min(1,max(0,(surrounding - minimum - 55)/80))
            }
        }
        return support
    }

    /// Test predicted seams against the sticker interiors on both axes.
    /// A single edge or outline can't by itself explain all twelve segments.
    private func score(_ lattice: Lattice) -> Double {
        var interior = 0.0, boundary = 0.0, outer = 0.0
        var supported = 0
        for direction in 0...1 {
            let across = direction == 0 ? lattice.column : lattice.row
            let along = direction == 0 ? lattice.row : lattice.column
            for row in -1...1 {
                let middle = lattice.center + along*Double(row)
                for sign in [-1.0,1.0] {
                    let step = across * sign
                    let seam = middle + step*0.5
                    var line = 0.0
                    for t in [-0.28,0.0,0.28] {
                        let p = seam + along*t
                        line += max(value(p), max(value(p-step*0.065),value(p+step*0.065))*0.86)
                    }
                    boundary += line/3
                    if line > 1.12 { supported += 1 }
                    interior += value(middle + step*0.24) + value(middle + step*0.76)
                    let rim = middle + step*1.5
                    outer += max(value(rim),value(rim-step*0.07),value(rim+step*0.07))
                }
            }
        }
        guard supported >= 8 else { return 0 }
        return (boundary + 0.22*outer - 0.45*interior)/12
    }

    func locate(near point: SamplePoint?) -> (grid: FaceGrid, score: Double)? {
        guard edges.count > size/2 else { return nil }
        let n = Double(size)
        let hint = point.map { $0 * n }
        let directions = stride(from: -60, through: 150, by: 3).map { axis($0, near: hint) }
        var best: Lattice?
        var quality = 0.0
        var bestRank = 0.0
        for i in 5...35 {
            let x = directions[i]
            for j in (i+25)...(i+35) {
                let y = directions[j]
                let det = x.normal.x*y.normal.y - x.normal.y*y.normal.x
                let u = SamplePoint(y.normal.y,-y.normal.x) / det
                let v = SamplePoint(-x.normal.y,x.normal.x) / det
                for a in x.pairs {
                    for b in y.pairs {
                        guard min(a.spacing,b.spacing) >= max(a.spacing,b.spacing)*0.62 else { continue }
                        let center = u*a.midpoint + v*b.midpoint
                        let lattice = Lattice(center: center, column: u*a.spacing, row: v*b.spacing)
                        let extent = (abs(lattice.column.x)+abs(lattice.row.x))*1.18
                        let height = (abs(lattice.column.y)+abs(lattice.row.y))*1.18
                        guard center.x >= extent, center.x < n-extent, center.y >= height, center.y < n-height else { continue }
                        let candidate = score(lattice)
                        guard candidate > (point == nil ? 0.53 : 0.39), candidate+0.4 > bestRank else { continue }
                        let rank = candidate + 0.1*junctionSupport(lattice)
                        if rank > bestRank {
                            best = lattice
                            quality = candidate
                            bestRank = rank
                        }
                    }
                }
            }
        }
        guard let best, quality > (point == nil ? 0.53 : 0.39) else { return nil }
        let grid = best.grid(size: n)
        return grid.usable ? (grid,quality) : nil
    }
}
