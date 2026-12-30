import Foundation

typealias Point3 = SIMD3<Int>

enum Face: Int, Codable, CaseIterable, Sendable {
    case up, right, front, down, left, back
    var letter: String { ["U", "R", "F", "D", "L", "B"][rawValue] }
    var name: String { ["Top", "Right", "Front", "Bottom", "Left", "Back"][rawValue] }
    var colorName: String { ["Yellow", "Red", "Blue", "White", "Orange", "Green"][rawValue] }
    var normal: Point3 {
        switch self {
        case .up: [0,1,0]
        case .right: [1,0,0]
        case .front: [0,0,1]
        case .down: [0,-1,0]
        case .left: [-1,0,0]
        case .back: [0,0,-1]
        }
    }
    var above: Face {
        switch self {
        case .up: .back
        case .down: .front
        default: .up
        }
    }
    var rightVector: Point3 { cross(above.normal, normal) }
    var start: Int { rawValue * 9 }
    var indices: Range<Int> { start..<(start + 9) }
    static let sides: [Face] = [.front, .right, .back, .left]
}

func dot(_ a: Point3, _ b: Point3) -> Int { a.x*b.x + a.y*b.y + a.z*b.z }
func cross(_ a: Point3, _ b: Point3) -> Point3 {
    [a.y*b.z - a.z*b.y, a.z*b.x - a.x*b.z, a.x*b.y - a.y*b.x]
}

struct Move: Equatable, Codable, Sendable {
    let face: Face
    let turns: Int
    let middle: Bool
    let wide: Bool

    init(_ face: Face, _ turns: Int = 1, middle: Bool = false, wide: Bool = false) {
        self.face = face
        self.turns = turns
        self.middle = middle
        self.wide = wide
    }

    var inverse: Move { Move(face, 4 - turns, middle: middle, wide: wide) }
    var notation: String { (middle ? "M" : wide ? "r" : face.letter) + ["", "", "2", "′"][turns] }
    var description: String {
        if middle { return ["", "Middle slice down", "Middle slice 180°", "Middle slice up"][turns] }
        let part = wide ? "Two right layers" : face.name + " face"
        return part + ["", " clockwise", " 180°", " counterclockwise"][turns]
    }

    func contains(_ p: Point3) -> Bool { wide ? p.x >= 0 : dot(face.normal, p) == (middle ? 0 : 1) }
    var index: Int { (middle ? 6 : wide ? 7 : face.rawValue) * 3 + turns - 1 }
    static let all = Face.allCases.flatMap { f in (1...3).map { Move(f, $0) } }
    static func parse(_ notation: String) -> [Move] {
        notation.split(separator: " ").map { token in
            let turns = token.last == "'" ? 3 : token.last == "2" ? 2 : 1
            if token.first == "M" { return Move(.left, turns, middle: true) }
            if token.first == "r" { return Move(.right, turns, wide: true) }
            let face = Face.allCases.first { $0.letter == token.prefix(1) }!
            return Move(face, turns)
        }
    }
}

// Each sticker has a cubie position and an outward normal. This is also the
// coordinate system used for the 3D animation and for reading the photo grids.
struct Sticker: Hashable, Sendable {
    let position: Point3
    let normal: Point3
    static let layout: [Sticker] = Face.allCases.flatMap { face in
        (0..<9).map { i in
            let dx = face.rightVector &* (i % 3 - 1)
            let dy = face.above.normal &* (1 - i / 3)
            return Sticker(position: face.normal &+ dx &+ dy, normal: face.normal)
        }
    }
    static let indices = Dictionary(uniqueKeysWithValues: layout.enumerated().map { ($1, $0) })

    func turned(_ move: Move) -> Sticker {
        guard move.contains(position) else { return self }
        let axis = move.face.normal
        func rotate(_ v: Point3) -> Point3 {
            var result = v
            for _ in 0..<move.turns {
                result = (axis &* dot(axis, result)) &- cross(axis, result)
            }
            return result
        }
        return Sticker(position: rotate(position), normal: rotate(normal))
    }
}

struct Cube: Codable, Equatable, Sendable {
    var tiles: [Face] = Face.allCases.flatMap { Array(repeating: $0, count: 9) }
    static let solved = Cube()
    static let parseSlices = Move.parse("M M2 M' r r2 r'")
    static let permutations: [[Int]] = (Move.all + parseSlices).map { move in
        Sticker.layout.map { Sticker.indices[$0.turned(move.inverse)]! }
    }

    func applying(_ moves: [Move]) -> Cube {
        var cube = self
        for move in moves { cube.tiles = Self.permutations[move.index].map { cube.tiles[$0] } }
        return cube
    }

    var firstTwoSolved: Bool {
        Face.allCases.allSatisfy { face in
            face.indices.allSatisfy { Sticker.layout[$0].position.y == 1 || tiles[$0] == face }
        }
    }
    var cross: Bool { [1,3,5,7].allSatisfy { tiles[$0] == .up } }
    var topSolved: Bool { tiles.prefix(9).allSatisfy { $0 == .up } }
    var cornersAligned: Bool { Face.sides.allSatisfy { tiles[$0.start] == tiles[$0.start + 2] } }
}

struct CubeError: LocalizedError {
    var errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

// Cyclic order matters: a reflected corner is not a legal rotation.
struct Pieces: Sendable {
    var cp = Array(0..<8), co = Array(repeating: 0, count: 8)
    var ep = Array(0..<12), eo = Array(repeating: 0, count: 12)
    static let corners: [[Face]] = [
        [.up,.right,.front], [.up,.front,.left], [.up,.left,.back], [.up,.back,.right],
        [.down,.front,.right], [.down,.left,.front], [.down,.back,.left], [.down,.right,.back]
    ]
    static let edges: [[Face]] = [
        [.up,.right], [.up,.front], [.up,.left], [.up,.back],
        [.down,.right], [.down,.front], [.down,.left], [.down,.back],
        [.front,.right], [.front,.left], [.back,.left], [.back,.right]
    ]
    static func indices(_ faces: [Face]) -> [Int] {
        let pos = faces.reduce(Point3.zero) { $0 &+ $1.normal }
        return faces.map { Sticker.indices[Sticker(position: pos, normal: $0.normal)]! }
    }

    init() {}
    init(_ cube: Cube) throws {
        guard cube.tiles.count == 54 else { throw CubeError("Read all six faces first.") }
        for face in Face.allCases {
            guard cube.tiles[face.start + 4] == face else { throw CubeError("Check the \(face.colorName.lowercased()) center.") }
            let count = cube.tiles.filter { $0 == face }.count
            if count != 9 {
                throw CubeError("There are \(count) \(face.colorName.lowercased()) stickers. Each color needs 9.")
            }
        }
        func read(_ group: [[Face]], name: String) throws -> ([Int],[Int]) {
            var order = [Int](), twists = [Int]()
            for slot in group {
                let colors = Self.indices(slot).map { cube.tiles[$0] }
                guard let id = group.firstIndex(where: { Set($0) == Set(colors) }),
                      !order.contains(id),
                      let twist = colors.firstIndex(of: group[id][0]),
                      colors[(twist + 1) % colors.count] == group[id][1] else {
                    let whereToLook = slot.map { $0.colorName.lowercased() }.joined(separator: ", ")
                    throw CubeError("Check the \(name) between the \(whereToLook) centers and the orientation of those faces.")
                }
                order.append(id)
                twists.append(twist)
            }
            return (order, twists)
        }
        (cp, co) = try read(Self.corners, name: "corner")
        (ep, eo) = try read(Self.edges, name: "edge")
        func parity(_ p: [Int]) -> Int {
            p.indices.reduce(0) { sum, i in sum + p.prefix(i).filter { $0 > p[i] }.count } % 2
        }
        guard co.reduce(0,+) % 3 == 0, eo.reduce(0,+) % 2 == 0, parity(cp) == parity(ep) else {
            throw CubeError("These stickers can’t be reached by turning a cube. Check the top edge of each photo and any similar colors.")
        }
    }
    static let changes: [Pieces] = Move.all.map { try! Pieces(Cube.solved.applying([$0])) }
    func moved(_ id: Int) -> Pieces {
        let change = Self.changes[id]
        var next = Pieces()
        next.cp = change.cp.map { cp[$0] }
        next.ep = change.ep.map { ep[$0] }
        next.co = (0..<8).map { (co[change.cp[$0]] + change.co[$0]) % 3 }
        next.eo = (0..<12).map { (eo[change.ep[$0]] + change.eo[$0]) % 2 }
        return next
    }
}
