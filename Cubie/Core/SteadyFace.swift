import Foundation

/// Collect trustworthy sticker readings over a short window. A miss can
/// pause a hold, but only a new matching observation can finish it.
struct SteadyFace {
    private struct Frame {
        let reading: FaceReading
        let time: Double
    }

    private var frames: [Frame] = []
    private var alternate: Frame?
    private(set) var progress = 0.0
    private(set) var preview: FaceReading?
    private(set) var needsHelp = false
    private(set) var trackID = UUID()
    // Avoid drawing a stray grid for a one-frame detection.
    var overlay: FaceReading? { frames.count >= 2 ? preview : nil }
    private var began = 0.0

    mutating func observe(_ input: FaceReading?, at time: Double) -> [Face]? {
        if let last = frames.last, time - last.time > 0.48 || time < last.time {
            self = SteadyFace()
        }
        guard let input, input.trackable else {
            if frames.isEmpty { preview = input }
            return nil
        }

        let current: FaceReading
        if let last = frames.last {
            if let match = compatible(input, with: last.reading) {
                current = match
            } else if let alternate, time - alternate.time < 0.36,
                      let match = compatible(input, with: alternate.reading) {
                // Two consecutive views of a new face supersede the old hold.
                self = SteadyFace()
                frames = [alternate]
                began = alternate.time
                current = match
            } else {
                // A single wrong center or wildly displaced detection is
                // frequently a reflection. Don't tear down the UI for it.
                alternate = Frame(reading: input, time: time)
                return nil
            }
        } else {
            current = input
            began = time
        }
        alternate = nil
        frames.removeAll { time - $0.time > 1.05 }
        if frames.count >= 7 { frames.removeFirst() }
        frames.append(Frame(reading: current, time: time))

        var colors = current.tiles
        var resolved = [Bool](repeating: false, count: 9)
        for i in colors.indices {
            var votes = [Int](repeating: 0, count: 6)
            var total = 0
            for frame in frames where frame.reading.confident[i] {
                votes[frame.reading.tiles[i].rawValue] += 1
                total += 1
            }
            let best = votes.indices.max { votes[$0] < votes[$1] }!
            if votes[best] * 2 > total {
                colors[i] = Face(rawValue: best)!
            } else if let preview {
                colors[i] = preview.tiles[i]
            }
            resolved[i] = votes[best] >= 3 && votes[best] * 3 >= total * 2
        }
        // Only the display is filtered. Never collect another color vote
        // from a predicted or smoothed sticker position.
        let visual = preview?.grid.following(current.grid) ?? current.grid
        preview = FaceReading(grid: visual, tiles: colors, confident: resolved)
        if let first = frames.first, time - first.time >= 0.18, resolved.allSatisfy({ $0 }) {
            progress = 1
            return colors
        }
        progress = max(progress, min(0.86, Double(frames.count) * 0.28))
        needsHelp = time - began > 1.2
        return nil
    }

    private func compatible(_ reading: FaceReading, with previous: FaceReading) -> FaceReading? {
        guard let aligned = reading.aligned(to: previous) else { return nil }
        let changes = aligned.tiles.indices.filter { i in
            aligned.confident[i] && previous.confident[i] && aligned.tiles[i] != previous.tiles[i]
        }
        return changes.count <= 2 ? aligned : nil
    }
}

extension FaceGrid {
    /// Filter movement shared by the entire face separately from corner
    /// shape changes. Tiny detector errors should not warp the 3×3 grid.
    func following(_ next: FaceGrid) -> FaceGrid {
        let changes = zip(next.corners, corners).map { $0 - $1 }
        let shift = changes.reduce(SamplePoint.zero, +) / 4
        let speed = hypot(shift.x, shift.y)
        let translation = speed < 0.0025 ? SamplePoint.zero : shift * min(0.93, 0.18 + speed*17)
        let shape = changes.map { $0 - shift }
        let spread = shape.map { hypot($0.x,$0.y) }.max() ?? 0
        let blend = spread < 0.003 ? 0 : min(0.84, 0.12 + 11*spread)
        return FaceGrid(corners: corners.indices.map { corners[$0] + translation + shape[$0]*blend })
    }
}
