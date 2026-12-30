import Foundation

struct Repeatable: RandomNumberGenerator {
    var state: UInt64 = 19
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }
}
var rng = Repeatable()
for m in Move.all + Cube.parseSlices {
    precondition(Cube.solved.applying([m, m.inverse]) == .solved)
    precondition(Cube.solved.applying(Array(repeating: m, count: 4)) == .solved)
}
for p in Pattern.all {
    precondition(p.cube.firstTwoSolved && p.cube != .solved)
    precondition(p.cube.applying(p.moves) == .solved)
    if !p.stage.isOLL { precondition(p.cube.topSolved) }
    if p.stage == .orient { precondition(p.cube.cross && !p.cube.topSolved) }
    if p.stage == .cross { precondition(!p.cube.cross) }
    for setup in [[], [Move(.up)], [Move(.up,2)], [Move(.up,3)]] {
        let c = p.cube.applying(setup)
        let steps = Walkthrough.lastLayer(c)!
        precondition(c.applying(steps.flatMap(\.moves)) == .solved)
    }
}
for _ in 0..<200 {
    let moves = (0..<28).map { _ in Move.all.randomElement(using: &rng)! }
    let cube = Cube.solved.applying(moves)
    let solved = try TwoPhase.solve(cube)
    precondition(cube.applying(solved) == .solved)
}
for _ in 0..<1000 {
    let moves = (0..<5).flatMap { _ in Pattern.all.randomElement(using: &rng)!.moves }
    let cube = Cube.solved.applying(moves)
    let steps = Walkthrough.lastLayer(cube)!
    precondition(cube.applying(steps.flatMap(\.moves)) == .solved)
}
func invalid(_ cube: Cube) { precondition((try? Pieces(cube)) == nil) }
var flipped = Cube.solved
flipped.tiles.swapAt(7, 19)
invalid(flipped)
var twisted = Cube.solved
twisted.tiles.swapAt(8, 9)
twisted.tiles.swapAt(9, 20)
invalid(twisted)
var swapped = Cube.solved
swapped.tiles.swapAt(10, 19)
invalid(swapped)
var wrong = Cube.solved
wrong.tiles[0] = .down
invalid(wrong)
print("Passed turn, 31 pattern, 200 scramble, 1,000 last layer and invalid cube checks.")
for pattern in Pattern.all {
    for rotation in 0..<4 {
        let guide = Walkthrough(pattern, rotation: rotation)
        precondition(guide.start.applying(guide.moves) == .solved)
    }
}
print("All four orientations of each case passed.")
for pattern in Pattern.all where !pattern.stage.isOLL {
    let plan = Walkthrough.lastLayer(pattern.cube)!
    precondition(plan.count == 1 && plan[0].name == pattern.name, pattern.name)
}

let pigments: [[UInt8]] = [[249,212,32],[235,38,52],[28,98,221],[229,223,211],[255,104,11],[11,180,96]]
let layout: [Face] = [.left,.up,.down,.right,.back,.up,.front,.back,.right]
var pixels = Array(repeating: UInt8(255), count: 90 * 90 * 4)
for y in 0..<90 {
    for x in 0..<90 {
        let cell = layout[y/30*3 + x/30]
        let rgb = pigments[cell.rawValue]
        let brightness = Double.random(in: 0.48...1, using: &rng)
        if rng.next() % 6 == 0 { continue } // scattered specular highlights
        for i in 0..<3 { pixels[4*(90*y+x)+i] = UInt8(Double(rgb[i]) * brightness) }
    }
}
precondition(FaceFinder(rgba: pixels, size: 90).sample(.standard).tiles == layout)
print("Named PLL recognition and color sampling passed.")

// Synthetic faces at different distances, angles, color layouts and offsets.
// These pixels have seams, light falloff, an uneven background and a small logo.
func fixture(_ tiles: [Face], center: SamplePoint, step: Double, angle: Double, tilt: Double = 0) -> FaceFinder {
    let size = 216
    var rgba = [UInt8](repeating: 255, count: size*size*4)
    let u = SamplePoint(cos(angle),sin(angle))
    let v = SamplePoint(-u.y,u.x)
    for i in 0..<(size*size) {
        let p = (SamplePoint(Double(i%size),Double(i/size)) - center) / step
        let y = (p*v).sum() / (1 - tilt)
        let x = ((p*u).sum() - tilt*y) / (1 + 0.06*y)
        let row = Int(y.rounded()+1), col = Int(x.rounded()+1)
        let dx = abs(x - x.rounded()), dy = abs(y - y.rounded())
        var color: [UInt8] = [147,136,129]
        if (0...2).contains(row), (0...2).contains(col) {
            color = [19,16,21]
            if max(dx,dy) < 0.445 && dx + dy < 0.805 {
                color = pigments[tiles[row*3 + col].rawValue]
                if row == 1 && col == 1 && max(dx,dy) < 0.08 { color = [255,255,255] }
            }
        }
        for channel in 0..<3 {
            rgba[4*i+channel] = UInt8(Double(color[channel]) * (0.94 - Double(i%size)/1200))
        }
    }
    return FaceFinder(rgba: rgba, size: size)
}
let scenes = [(SamplePoint(78,118),30.0,0.33,0.13),
              (SamplePoint(146,58),20.0,-0.47,0.15),
              (SamplePoint(106,110),54.0,-0.15,0.05)]
for (center, step, angle, tilt) in scenes {
    for face in Face.allCases {
        for stickers in [Array(repeating: face, count: 9), Array(Pattern.all[0].cube.tiles[face.indices]), layout] {
            let photo = fixture(stickers, center: center, step: step, angle: angle, tilt: tilt)
            let result = photo.find()
            precondition(result?.tiles == stickers && result?.reliable == true, "Detection failed at \(angle) for \(stickers)")
        }
    }
}
let blank = FaceFinder(rgba: [UInt8](repeating: 156, count: 120*120*4), size: 120)
precondition(blank.find() == nil)
let found = fixture(layout, center: [78,118], step: 30, angle: 0.28).find()!
var hold = SteadyFace()
precondition(hold.progress(found, expected: .front, at: 0) == 0)
precondition(hold.progress(found, expected: .back, at: 0.15) == 0)
precondition(hold.progress(found, expected: .back, at: 0.45) < 1)
precondition(hold.progress(found, expected: .back, at: 0.8) == 1)
precondition(hold.progress(nil, expected: .back, at: 0.9) == 0)
precondition(hold.progress(found, expected: .back, at: 1.0) == 0)
print("Passed 54 offset, tilted and rotated scans, plus empty frame and steady capture checks.")
