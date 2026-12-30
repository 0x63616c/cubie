import Foundation

enum Stage: String, CaseIterable, Sendable {
    case cross = "Make the cross"
    case orient = "Turn the corners"
    case corners = "Position the corners"
    case edges = "Position the edges"
    case full = "More PLL cases"

    var isOLL: Bool { self == .cross || self == .orient }
}

struct Pattern: Identifiable, Sendable {
    let name: String
    let alias: String
    let stage: Stage
    let moves: [Move]
    let cube: Cube
    let hint: String
    var id: String { name }
    init(_ name: String, _ alias: String, _ stage: Stage, _ algorithm: String, _ hint: String) {
        self.name = name
        self.alias = alias
        self.stage = stage
        self.hint = hint
        moves = Move.parse(algorithm)
        cube = Cube.solved.applying(moves.reversed().map(\.inverse))
    }

    static let all: [Pattern] = [
        Pattern("Fish", "Sune", .orient, "R U R' U R U2 R'", "Yellow on top at front left, facing you at front right."),
        Pattern("Reverse fish", "Anti-Sune", .orient, "R U2 R' U' R U' R'", "Yellow on top at back right, facing you at front left."),
        Pattern("Headlights", "OLL 23", .orient, "R2 D R' U2 R D' R' U2 R'", "Point the two yellow headlights toward you."),
        Pattern("Bowtie", "OLL 25", .orient, "F' r U R' U' r' F R", "Yellow corners at front left and back right. Look for yellow facing you on the right."),
        Pattern("Chameleon", "OLL 24", .orient, "r U R' U' r' F R F'", "Hold the two yellow corners on the right."),
        Pattern("Double fish", "OLL 21", .orient, "R U R' U R U' R' U R U2 R'", "Hold the yellow headlights on the left and right."),
        Pattern("Pi", "OLL 22", .orient, "R U2 R2 U' R2 U' R2 U2 R", "Hold the pair of yellow headlights on your left."),
        Pattern("Line", "Edges", .cross, "F R U R' U' F'", "Hold the yellow line horizontally. Ignore the corners."),
        Pattern("L shape", "Edges", .cross, "F U R U' R' F'", "Point the yellow edges back and left. Ignore the corners."),
        Pattern("Dot", "Edges", .cross, "F R U R' U' F' U2 F U R U' R' F'", "No yellow edges on top. Start from any side."),
        Pattern("Adjacent", "T perm", .corners, "R U R' U' R' F R2 U' R' U' R U R' F'", "Hold the matching pair of corner stickers on your left."),
        Pattern("Diagonal", "Y perm", .corners, "F R U' R' U' R U R' F' R U R' U' R' F R F'", "No side has matching corners. Start with any side facing you."),
        Pattern("Ua perm", "Three edges", .edges, "R U' R U R U R U' R' U' R2", "Hold the solid row at the back. The front edge moves right."),
        Pattern("Ub perm", "Three edges", .edges, "R2 U R U R' U' R' U' R' U R'", "Hold the solid row at the back. The front edge moves left."),
        Pattern("H perm", "Opposite", .edges, "M2 U M2 U2 M2 U M2", "All four edges swap with their opposites. Start from any side."),
        Pattern("Z perm", "Adjacent", .edges, "M2 U M2 U M' U2 M2 U2 M' U2", "The front edge and the right edge swap places."),
        Pattern("Aa perm", "Corners", .full, "R' F R' B2 R F' R' B2 R2", "Hold the matching corners on the back and the two-sticker block on the front left."),
        Pattern("Ab perm", "Corners", .full, "R2 B2 R F R' B2 R F' R", "Hold the matching corners on the right and the two-sticker block on the front left."),
        Pattern("E perm", "Corners", .full, "R B' R' F R B R' F' R B R' F R B' R' F'", "Check the direction of each matching edge and corner."),
        Pattern("F perm", "Opposite edges", .full, "R' U' F' R U R' U' R' F R2 U' R' U' R U R' U R", "Keep the solid row on your left. The front and back edges trade places."),
        Pattern("Ga perm", "G family", .full, "R2 U R' U R' U' R U' R2 D U' R' U R D'", "Hold the matching corners on the left and the two-sticker block at the front right."),
        Pattern("Gb perm", "G family", .full, "R' U' R U D' R2 U R' U R U' R U' R2 D", "Matching corners on the left. The block is on the right side, toward the back."),
        Pattern("Gc perm", "G family", .full, "R2 U' R U' R U R' U R2 D' U R U' R' D", "Matching corners on the left. The block is on the right side, toward the front."),
        Pattern("Gd perm", "G family", .full, "R U R' U' D R2 U' R U' R' U R' U R2 D'", "Matching corners on the left. The front part of the right row matches the back center."),
        Pattern("Ja perm", "Adjacent", .full, "L' U' L F L' U' L U L F' L2 U L U", "Hold the solid row on your right. Look for a pair at the front left."),
        Pattern("Jb perm", "Adjacent", .full, "R U R' F' R U R' U' R' F R2 U' R' U'", "Hold the solid row on your left. Look for a pair at the front right."),
        Pattern("Na perm", "Diagonal", .full, "R U R' U R U R' F' R U R' U' R' F R2 U' R' U2 R U' R'", "On each face the middle sticker matches the one on its right."),
        Pattern("Nb perm", "Diagonal", .full, "R' U R U' R' F' U' F R U R' F R' F' R U' R", "On each face the middle sticker matches the one on its left."),
        Pattern("Ra perm", "Adjacent", .full, "R U' R' U' R U R D R' U' R D' R' U2 R' U'", "Keep the matching corners on the left. The other pair sits at front left."),
        Pattern("Rb perm", "Adjacent", .full, "R2 F R U R U' R' F' R U2 R' U2 R", "Keep the matching corners on the left. Find the adjacent block on the back row."),
        Pattern("V perm", "Diagonal", .full, "R' U R' U' R D' R' D R' U D' R2 U' R2 D R2", "Hold the two matching blocks together at the front left corner.")
    ]
}

struct Chapter: Equatable, Sendable {
    let name: String
    let moves: [Move]
}

struct Walkthrough: Identifiable, Sendable {
    let id = UUID()
    let start: Cube
    let chapters: [Chapter]
    let pattern: Pattern?
    var moves: [Move] { chapters.flatMap(\.moves) }

    init(practice turns: [Move]) {
        start = Cube.solved.applying(turns.reversed().map(\.inverse))
        pattern = nil
        chapters = [Chapter(name: "Practice solve", moves: turns)]
    }

    init(_ example: Pattern, rotation: Int = 0) {
        let count = rotation % 4
        let grip = count == 0 ? [] : [Move(.up, count)]
        start = example.cube.applying(grip)
        pattern = example
        let setup = grip.isEmpty ? [] : [Chapter(name: "Set up", moves: grip.map(\.inverse))]
        chapters = setup + [Chapter(name: example.name, moves: example.moves)]
    }

    init(cube: Cube) throws {
        _ = try Pieces(cube)
        guard cube != .solved else { throw CubeError("All six faces are already solved.") }
        start = cube
        pattern = nil
        if cube.firstTwoSolved, let plan = Self.lastLayer(cube) {
            chapters = plan
        } else {
            chapters = [Chapter(name: "Your solve", moves: try TwoPhase.solve(cube))]
        }
    }

    // Try each grip by turning U. Match the goal of this stage only, so the
    // unimportant stickers in the reference diagram never affect recognition.
    static func lastLayer(_ cube: Cube) -> [Chapter]? {
        var result: [Chapter] = []
        var current = cube
        let setups = [[], [Move(.up)], [Move(.up, 3)], [Move(.up, 2)]]
        func match(_ stage: Stage, goal: (Cube) -> Bool) -> Bool {
            if goal(current) { return true }
            for setup in setups {
                let adjusted = current.applying(setup)
                for example in Pattern.all where example.stage == stage {
                    let test = adjusted.applying(example.moves)
                    if goal(test) {
                        result.append(Chapter(name: example.name, moves: setup + example.moves))
                        current = test
                        return true
                    }
                }
            }
            return false
        }
        guard match(.cross, goal: { $0.cross }), match(.orient, goal: { $0.topSolved }) else { return nil }

        // An oriented layer has just 21 nontrivial permutation cases. Prefer
        // the single named algorithm, allowing a setup and final U adjustment.
        func aligned(_ c: Cube) -> Bool { setups.contains { c.applying($0) == .solved } }
        if !match(.edges, goal: aligned) && !match(.corners, goal: aligned) && !match(.full, goal: aligned) {
            guard match(.corners, goal: { $0.cornersAligned }), match(.edges, goal: aligned) else { return nil }
        }
        if current != .solved {
            guard let align = setups.first(where: { current.applying($0) == .solved }) else { return nil }
            result.append(Chapter(name: "Align the top", moves: align))
        }
        return result
    }
}
