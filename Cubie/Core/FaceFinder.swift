import Foundation

typealias SamplePoint = SIMD2<Double>

/// Clockwise corner sticker centers in the normalized viewfinder square.
struct FaceGrid: Equatable, Sendable {
    var corners: [SamplePoint]
    static let standard = FaceGrid(corners: [[0.2,0.2],[0.8,0.2],[0.8,0.8],[0.2,0.8]])

    func point(x: Double, y: Double) -> SamplePoint {
        let top = corners[0] + (corners[1] - corners[0]) * x
        let bottom = corners[3] + (corners[2] - corners[3]) * x
        return top + (bottom - top) * y
    }

    var centers: [SamplePoint] {
        (0..<9).map { point(x: Double($0 % 3)/2, y: Double($0 / 3)/2) }
    }

    var usable: Bool {
        for i in 0..<4 {
            let p = corners[i], a = corners[(i+1)%4] - p, b = corners[(i+3)%4] - p
            if p.min() < 0 || p.max() > 1 || a.x*b.y - a.y*b.x < 0.012 { return false }
        }
        return true
    }

    func distance(to other: FaceGrid) -> Double {
        zip(corners, other.corners).map { ($0 - $1).magnitude }.max() ?? 1
    }
}

private extension SamplePoint {
    var magnitude: Double { sqrt(x*x + y*y) }
}

struct FaceReading: Sendable {
    let grid: FaceGrid
    let tiles: [Face]
    let reliable: Bool

    // Near 45° either corner can become the grid origin from frame to frame.
    // Rotate colors and corners together before resetting a steady hold.
    func agrees(with other: FaceReading) -> Bool {
        guard tiles[4] == other.tiles[4] else { return false }
        var colors = tiles
        var aligned = grid
        for _ in 0..<4 {
            if colors == other.tiles && aligned.distance(to: other.grid) < 0.05 { return true }
            colors = FaceScan.clockwise(colors)
            let last = aligned.corners.removeLast()
            aligned.corners.insert(last, at: 0)
        }
        return false
    }
}

/// Segment sticker interiors before fitting a lattice. This avoids requiring
/// a black outline around the entire cube or a known camera distance.
struct FaceFinder {
    let rgba: [UInt8]
    let size: Int

    private struct Patch {
        var center: SamplePoint
        var side: Double
    }

    private func rgb(_ i: Int) -> SIMD3<Double> {
        SIMD3(Double(rgba[4*i]), Double(rgba[4*i+1]), Double(rgba[4*i+2]))
    }

    // Label connected pixels, using brightness edges to separate neighboring
    // stickers of the same color on a stickerless cube.
    private func patches() -> [Patch] {
        var map = [UInt8](repeating: 0, count: size*size)
        var luma = map
        for i in map.indices {
            let pixel = rgb(i)
            let value = pixel.max()
            if value < 45 { continue }
            let face = ColorReader.classify(pixel)
            if face == .down && value < 82 { continue }
            map[i] = UInt8(face.rawValue + 1)
            luma[i] = UInt8(value)
        }
        var output = [Patch]()
        var queue = [Int]()
        let minArea = max(24, size*size/1300)
        for seed in map.indices where map[seed] != 0 {
            let label = map[seed]
            queue.removeAll(keepingCapacity: true)
            queue.append(seed)
            map[seed] = 0
            var index = 0, xSum = 0, ySum = 0
            var x0 = size, y0 = size, x1 = 0, y1 = 0
            while index < queue.count {
                let i = queue[index], x = i % size, y = i / size
                index += 1
                xSum += x
                ySum += y
                x0 = min(x0,x)
                y0 = min(y0,y)
                x1 = max(x1,x)
                y1 = max(y1,y)
                func visit(_ j: Int) {
                    guard map[j] == label, abs(Int(luma[i]) - Int(luma[j])) < 40 else { return }
                    map[j] = 0
                    queue.append(j)
                }
                if x > 0 { visit(i-1) }
                if x+1 < size { visit(i+1) }
                if y > 0 { visit(i-size) }
                if y+1 < size { visit(i+size) }
            }
            let w = x1-x0+1, h = y1-y0+1
            guard index >= minArea, max(w,h) < size/2, min(w,h)*2 >= max(w,h),
                  index * 5 > 2*w*h else { continue }
            output.append(Patch(center: SamplePoint(Double(xSum), Double(ySum)) / Double(index),
                                side: sqrt(Double(index))))
        }
        return Array(output.sorted { $0.side > $1.side }.prefix(36))
    }

    func find(near hint: SamplePoint? = nil) -> FaceReading? {
        guard size >= 24 else { return nil }
        let patches = findPatches(near: hint).flatMap { hasStickerBoundaries($0) ? $0 : nil }
        if let patches, patches.reliable { return patches }
        if let fit = SeamFinder(self).locate(near: hint) {
            let read = sample(fit.grid)
            let certain = fit.score >= (hint == nil ? 0.71 : 0.59) && read.reliable
            if hasStickerBoundaries(read) && (certain || patches == nil) {
                return FaceReading(grid: fit.grid, tiles: read.tiles, reliable: certain)
            }
        }
        return patches
    }

    /// A patterned wall can have equally spaced edges. Two stickers of the
    /// same color should have a narrow seam that is darker than *both* sides.
    /// Measure five parallel profiles across each of the twelve boundaries.
    private func hasStickerBoundaries(_ read: FaceReading) -> Bool {
        let points = read.grid.centers.map { $0 * Double(size) }
        func brightness(_ position: SamplePoint) -> Double {
            let x = min(size-1, max(0, Int(position.x.rounded())))
            let y = min(size-1, max(0, Int(position.y.rounded())))
            return rgb(y*size+x).max()
        }
        var matched = 0
        for direction in [1,3] {
            let perpendicular = 4 - direction
            var support = 0
            for i in 0..<9 where direction == 1 ? i%3 < 2 : i < 6 {
                let j = i+direction
                if read.tiles[i] != read.tiles[j] {
                    support += 1
                    continue
                }
                let middle = (points[i]+points[j])*0.5
                let step = points[j]-points[i]
                let line = (points[4+perpendicular]-points[4-perpendicular])*0.5
                // A real seam continues along the same line. Stripes and
                // noise can have dark pixels at unrelated offsets.
                var votes = [Int](repeating: 0, count: 7)
                for t in [-0.28,-0.14,0,0.14,0.28] {
                    let p = middle + line*t
                    let left = brightness(p-step*0.24), right = brightness(p+step*0.24)
                    let ramp = abs(left-brightness(p-step*0.36)) + abs(right-brightness(p+step*0.36))
                    let low = min(left,right)
                    guard low >= 42, ramp < low*0.24 else { continue }
                    let threshold = low - max(6, 0.064*low + 0.5*ramp)
                    for offset in -3...3 {
                        if brightness(p+step*(Double(offset)*0.043)) < threshold { votes[offset+3] += 1 }
                    }
                }
                if votes.contains(where: { $0 >= 3 }) { support += 1 }
            }
            if support < 4 { return false }
            matched += support
        }
        return matched >= 9
    }

    /// Try adjacent right/down vectors, then choose the 3×3 window with the
    /// most matching sticker centers. Iterating local triples tolerates missing
    /// components caused by logos, highlights or hands near the edge.
    private func findPatches(near hint: SamplePoint?) -> FaceReading? {
        let regions = patches()
        guard regions.count >= 6 else { return nil }
        var bestScore = 5.4
        var bestGrid: FaceGrid?
        var bestCount = 0
        for anchor in regions {
            for right in regions {
                let u = right.center - anchor.center
                let a = u.magnitude
                guard u.x > 0.58*a, a > anchor.side*0.8, a < anchor.side*1.84,
                      right.side > a*0.47, right.side < a*1.26 else { continue }
                for below in regions {
                    let v = below.center - anchor.center
                    let b = v.magnitude
                    let area = u.x*v.y - u.y*v.x
                    guard v.y > 0.58*b, area > a*b*0.83, b > 0.58*a, b < 1.65*a,
                          below.side > b*0.47, below.side < b*1.26 else { continue }
                    // The anchor can occupy any one of the upper left 2×2 cells.
                    for k in 0..<4 {
                        let origin = anchor.center - u * Double(k%2) - v * Double(k/2)
                        if let hint, (origin + u + v - hint * Double(size)).magnitude > 0.7 * max(a,b) { continue }
                        var hits = [SamplePoint?](repeating: nil, count: 9)
                        var score = 0.0
                        for region in regions {
                            guard region.side > 0.42 * min(a,b), region.side < 1.32 * max(a,b) else { continue }
                            let d = region.center - origin
                            let x = (d.x*v.y - d.y*v.x)/area
                            let y = (u.x*d.y - u.y*d.x)/area
                            let col = Int(x.rounded()), row = Int(y.rounded())
                            guard (0...2).contains(row), (0...2).contains(col) else { continue }
                            let error = SamplePoint(x-Double(col),y-Double(row)).magnitude
                            guard error < 0.34, hits[row*3+col] == nil else { continue }
                            hits[row*3+col] = region.center
                            score += 1 - error*0.75
                        }
                        guard score > bestScore else { continue }
                        let count = hits.compactMap { $0 }.count
                        guard count >= 6 else { continue }
                        let points = [0,2,8,6].map { i in
                            let estimated = origin + u * Double(i%3) + v * Double(i/3)
                            return (hits[i] ?? estimated) / Double(size)
                        }
                        let grid = FaceGrid(corners: points)
                        guard grid.usable else { continue }
                        bestGrid = grid
                        bestCount = count
                        bestScore = score
                    }
                }
            }
        }
        guard let grid = bestGrid else { return nil }
        let read = sample(grid)
        return FaceReading(grid: grid, tiles: read.tiles, reliable: bestCount >= 8 && read.reliable)
    }

    func sample(_ grid: FaceGrid) -> FaceReading {
        let step = (grid.corners[1] - grid.corners[0]).magnitude * 0.5
        let height = (grid.corners[3] - grid.corners[0]).magnitude * 0.5
        let spacing = min(step, height) * Double(size)
        var confident = true
        let tiles = grid.centers.enumerated().map { index, point -> Face in
            // A printed logo often covers the center cap. Sample a ring inside
            // that sticker, leaving the other eight small patches unchanged.
            let isCenter = index == 4 && spacing >= 9
            let radius = max(1, Int(isCenter ? spacing * 0.31 : step * Double(size) * 0.16))
            let inner = Int(spacing * 0.15)
            let x = min(size-1, max(0, Int(point.x * Double(size))))
            let y = min(size-1, max(0, Int(point.y * Double(size))))
            var counts = [Int](repeating: 0, count: 6)
            var total = 0
            for r in max(0,y-radius)...min(size-1,y+radius) {
                for c in max(0,x-radius)...min(size-1,x+radius) {
                    if isCenter {
                        let distance = (r-y)*(r-y) + (c-x)*(c-x)
                        if distance < inner*inner || distance > radius*radius { continue }
                    }
                    let color = rgb(r*size+c)
                    total += 1
                    if color.max() < 45 { continue }
                    counts[ColorReader.classify(color).rawValue] += 1
                }
            }
            let choice = counts.indices.max { counts[$0] < counts[$1] }!
            if total == 0 || counts[choice]*10 < total*7 { confident = false }
            return Face(rawValue: choice)!
        }
        return FaceReading(grid: grid, tiles: tiles, reliable: confident)
    }
}

/// Require agreement in position and color across a brief, continuous hold.
struct SteadyFace {
    private var last: FaceReading?
    private var began = 0.0
    private var previous = 0.0

    mutating func progress(_ reading: FaceReading?, expected: Face, at time: Double) -> Double {
        guard let reading, reading.reliable, reading.tiles[4] == expected else {
            last = nil
            return 0
        }
        if let last, time - previous < 0.45, last.agrees(with: reading) {
            previous = time
            return min(1, (time - began) / 0.62)
        }
        last = reading
        began = time
        previous = time
        return 0
    }
}
