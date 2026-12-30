import Foundation

/// Keep the six readings independent until review can reconstruct their grip.
struct FaceScan: Sendable {
    static let order: [Face] = Face.sides + [.up, .down]
    private(set) var saved: Set<Face> = []
    var cube = Cube.solved
    var remaining: [Face] { Self.order.filter { !saved.contains($0) } }

    func accepts(_ center: Face, replacing: Face?) -> Bool {
        if let replacing { return center == replacing }
        return !saved.contains(center)
    }

    func isDuplicate(_ tiles: [Face]) -> Bool {
        guard tiles.count == 9, saved.contains(tiles[4]) else { return false }
        let recorded = cube.tiles[tiles[4].indices]
        var rotated = tiles
        for _ in 0..<4 {
            if recorded.elementsEqual(rotated) { return true }
            rotated = Self.clockwise(rotated)
        }
        return false
    }

    @discardableResult
    mutating func record(_ tiles: [Face], replacing: Face? = nil) -> Bool {
        guard tiles.count == 9, accepts(tiles[4], replacing: replacing) else { return false }
        let face = tiles[4]
        cube.tiles.replaceSubrange(face.indices, with: tiles)
        saved.insert(face)
        return true
    }

    mutating func saveEdit(_ face: Face) { saved.insert(face) }

    mutating func rotate(_ face: Face) {
        cube.tiles.replaceSubrange(face.indices, with: Self.clockwise(Array(cube.tiles[face.indices])))
    }

    static func clockwise(_ face: [Face]) -> [Face] {
        [6,3,0,7,4,1,8,5,2].map { face[$0] }
    }

    func review() -> ScanReview {
        guard saved.count == 6 else { return .issue("Scan the remaining faces.", nil) }
        let counts = Dictionary(grouping: cube.tiles, by: { $0 }).mapValues(\.count)
        if let extra = Face.allCases.max(by: { counts[$0, default: 0] < counts[$1, default: 0] }),
           let missing = Face.allCases.min(by: { counts[$0, default: 0] < counts[$1, default: 0] }),
           let high = counts[extra], high > 9, let low = counts[missing] {
            // Test a single possible misread against the physical cube. Suggest
            // it only if no other sticker could account for the discrepancy.
            if high == 10, low == 8, counts.values.filter({ $0 != 9 }).count == 2 {
                var suggestion: Int?
                for i in cube.tiles.indices where i % 9 != 4 && cube.tiles[i] == extra {
                    var corrected = cube
                    corrected.tiles[i] = missing
                    if !Self.assemble(corrected, firstOnly: true).isEmpty {
                        if suggestion != nil { suggestion = nil; break }
                        suggestion = i
                    }
                }
                if let suggestion {
                    return .issue("Is the marked sticker \(missing.colorName.lowercased())?", Correction(index: suggestion, color: missing))
                }
            }
            return .issue("Found \(high) \(extra.colorName.lowercased()) and \(low) \(missing.colorName.lowercased()) stickers. Check the \(extra.colorName.lowercased()) ones.", nil)
        }
        let matches = Self.assemble(cube)
        if matches.isEmpty {
            return .issue("These faces don’t fit together. Tap a face to check its colors or rescan it.", nil)
        }
        return .matching(matches)
    }

    // Each photo has four possible rotations. Reject impossible pairs as soon
    // as both faces of an edge are known. Pieces checks the remaining physical
    // constraints, including mirrored corners and permutation parity.
    private static func assemble(_ input: Cube, firstOnly: Bool = false) -> [Cube] {
        let order: [Face] = [.up, .front, .right, .back, .left, .down]
        let edges = Pieces.edges.map(Pieces.indices)
        let checks = order.indices.map { i in
            edges.filter { pair in
                pair.contains(where: order[i].indices.contains) &&
                pair.allSatisfy { index in order[...i].contains { $0.indices.contains(index) } }
            }
        }
        let variants = order.map { face in
            var tiles = Array(input.tiles[face.indices])
            var options = [tiles]
            for _ in 1...3 {
                tiles = clockwise(tiles)
                if tiles == options[0] { break }
                options.append(tiles)
            }
            return options
        }
        var candidate = input
        var results: [Cube] = []
        func search(_ depth: Int, used: UInt64) {
            if depth == order.count {
                if (try? Pieces(candidate)) != nil { results.append(candidate) }
                return
            }
            variantsLoop: for tiles in variants[depth] {
                candidate.tiles.replaceSubrange(order[depth].indices, with: tiles)
                var next = used
                for pair in checks[depth] {
                    let a = candidate.tiles[pair[0]].rawValue, b = candidate.tiles[pair[1]].rawValue
                    // Opposite faces are three positions apart in Face.allCases.
                    if a % 3 == b % 3 { continue variantsLoop }
                    let bit = UInt64(1) << (min(a,b)*6 + max(a,b))
                    if next & bit != 0 { continue variantsLoop }
                    next |= bit
                }
                search(depth + 1, used: next)
                if firstOnly && !results.isEmpty { return }
            }
        }
        search(0, used: 0)
        return results
    }
}

struct Correction: Sendable {
    let index: Int
    let color: Face
}

enum ScanReview: Sendable {
    case ready(Cube)
    case choose(Face, [Cube], [[Face]])
    case issue(String, Correction?)

    static func matching(_ matches: [Cube]) -> ScanReview {
        if matches.count == 1 { return .ready(matches[0]) }
        // Ask about the face that distinguishes the most possibilities.
        var best = Face.front, choices = [[Face]]()
        for face in FaceScan.order {
            var unique = [[Face]]()
            for cube in matches {
                let tiles = Array(cube.tiles[face.indices])
                if !unique.contains(tiles) { unique.append(tiles) }
            }
            if unique.count > choices.count { choices = unique; best = face }
        }
        return .choose(best, matches, choices)
    }

    func choosing(_ tiles: [Face]) -> ScanReview {
        guard case let .choose(face, matches, options) = self, options.contains(tiles) else { return self }
        return .matching(matches.filter { $0.tiles[face.indices].elementsEqual(tiles) })
    }
}
