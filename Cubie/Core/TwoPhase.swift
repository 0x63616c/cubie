import Foundation

// Two-phase search after Kociemba. The tables contain distances for *pairs*
// of coordinates. Their maximum is a lower bound for the remaining turns.
private enum Coordinates {
    static let sliceMasks = (0..<4096).reversed().filter { $0.nonzeroBitCount == 4 }
    static let sliceIndex: [Int] = {
        var result = [Int](repeating: 0, count: 4096)
        for (i, mask) in sliceMasks.enumerated() { result[mask] = i }
        return result
    }()

    static func orientation(_ values: [Int], _ base: Int) -> Int {
        values.dropLast().reduce(0) { $0 * base + $1 }
    }
    static func decode(_ value: Int, _ n: Int, _ base: Int) -> [Int] {
        var x = value, sum = 0
        var v = [Int](repeating: 0, count: n)
        for i in (0..<(n - 1)).reversed() {
            v[i] = x % base
            sum += v[i]
            x /= base
        }
        v[n - 1] = (base - sum % base) % base
        return v
    }
    static func rank(_ v: [Int]) -> Int {
        var result = 0
        for i in v.indices {
            result *= v.count - i
            for j in (i + 1)..<v.count where v[j] < v[i] { result += 1 }
        }
        return result
    }
    static func permutation(_ value: Int, _ n: Int) -> [Int] {
        var v = Array(0..<n), x = value
        for i in (0..<n).reversed() {
            v[i] = x % (n - i)
            x /= n - i
            for j in (i + 1)..<n where v[j] >= v[i] { v[j] += 1 }
        }
        return v
    }
}

private struct Phase: Sendable {
    let moves: [Int]
    let a, b, c: [UInt16]
    let ac, bc: [UInt8]
    let width: Int

    init(second: Bool) {
        typealias C = Coordinates
        let ids = Move.all.indices.filter {
            !second || $0 / 3 % 3 == 0 || $0 % 3 == 1
        }
        moves = ids
        let changes = ids.map { Pieces.changes[$0] }
        func table(_ n: Int, _ decode: (Int) -> [Int], _ advance: ([Int], Pieces) -> Int) -> [UInt16] {
            var data = [UInt16]()
            data.reserveCapacity(n * ids.count)
            for i in 0..<n {
                let state = decode(i)
                for move in changes { data.append(UInt16(advance(state, move))) }
            }
            return data
        }
        if second {
            width = 24
            a = table(40320, { C.permutation($0, 8) }) { v, m in C.rank(m.cp.map { v[$0] }) }
            b = table(40320, { C.permutation($0, 8) }) { v, m in C.rank(m.ep.prefix(8).map { v[$0] }) }
            c = table(24, { C.permutation($0, 4) }) { v, m in C.rank(m.ep.suffix(4).map { v[$0 - 8] }) }
        } else {
            width = 495
            a = table(2187, { C.decode($0, 8, 3) }) { v, m in
                C.orientation((0..<8).map { (v[m.cp[$0]] + m.co[$0]) % 3 }, 3)
            }
            b = table(2048, { C.decode($0, 12, 2) }) { v, m in
                C.orientation((0..<12).map { v[m.ep[$0]] ^ m.eo[$0] }, 2)
            }
            c = table(495, { i in (0..<12).map { (C.sliceMasks[i] >> $0) & 1 } }) { v, m in
                var mask = 0
                for i in 0..<12 { mask |= v[m.ep[i]] << i }
                return C.sliceIndex[mask]
            }
        }
        func distances(_ x: [UInt16], _ y: [UInt16]) -> [UInt8] {
            let count = ids.count, size = y.count / count
            let length = x.count / count * size
            var dist = [UInt8](repeating: .max, count: length)
            var queue = [Int](repeating: 0, count: length)
            var head = 0, tail = 1
            dist[0] = 0
            while head < tail {
                let current = queue[head]
                head += 1
                let i = current / size * count, j = current % size * count
                for k in 0..<count {
                    let next = Int(x[i + k]) * size + Int(y[j + k])
                    if dist[next] == .max {
                        dist[next] = dist[current] + 1
                        queue[tail] = next
                        tail += 1
                    }
                }
            }
            return dist
        }
        ac = distances(a, c)
        bc = distances(b, c)
    }

    func search(_ i: Int, _ j: Int, _ k: Int, limit: Int) throws -> [Int] {
        var path = [Int]()
        func visit(_ i: Int, _ j: Int, _ k: Int, _ left: Int, _ last: Int) -> Bool {
            if ac[i * width + k] > left || bc[j * width + k] > left { return false }
            if left == 0 { return i == 0 && j == 0 && k == 0 }
            let n = moves.count
            for m in moves.indices {
                let id = moves[m], face = id / 3
                // Successive opposite faces commute. Keep one ordering.
                if face == last || face + 3 == last { continue }
                let z = Int(c[k*n + m]), x = Int(a[i*n + m])
                if ac[x * width + z] >= left { continue }
                let y = Int(b[j*n + m])
                if bc[y * width + z] >= left { continue }
                path.append(id)
                if visit(x, y, z, left - 1, face) { return true }
                path.removeLast()
            }
            return false
        }
        for depth in 0...limit {
            try Task.checkCancellation()
            if visit(i, j, k, depth, -1) { return path }
        }
        throw CubeError("Couldn’t find a solution. Check the stickers on each face.")
    }
}

enum TwoPhase {
    private static let first = Phase(second: false)
    private static let second = Phase(second: true)

    static func solve(_ cube: Cube) throws -> [Move] {
        typealias C = Coordinates
        let start = try Pieces(cube)
        var mask = 0
        for i in 0..<12 where start.ep[i] >= 8 { mask |= 1 << i }
        let path = try first.search(C.orientation(start.co, 3), C.orientation(start.eo, 2),
                                    C.sliceIndex[mask], limit: 12)
        let mid = path.reduce(start) { $0.moved($1) }
        let finish = try second.search(C.rank(mid.cp), C.rank(Array(mid.ep.prefix(8))),
                                       C.rank(Array(mid.ep.suffix(4))), limit: 18)
        var result = [Move]()
        for idx in path + finish {
            let move = Move.all[idx]
            if result.last?.face == move.face {
                let count = (result.removeLast().turns + move.turns) % 4
                if count > 0 { result.append(Move(move.face, count)) }
            } else { result.append(move) }
        }
        guard cube.applying(result) == .solved else { throw CubeError("Please recheck the cube.") }
        return result
    }
}
