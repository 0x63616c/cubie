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
precondition(hold.observe(found, at: 0) == nil)
precondition(hold.observe(found, at: 0.12) == nil)
let beforeMiss = hold.progress
precondition(hold.observe(nil, at: 0.24) == nil && hold.progress == beforeMiss)
precondition(hold.observe(found, at: 0.36) == layout)
precondition(hold.observe(nil, at: 1.0) == nil && hold.progress == 0 && hold.preview == nil)
precondition(hold.observe(found, at: 1.1) == nil)
print("Passed 54 offset, tilted and rotated scans, plus empty frame and steady capture checks.")

// The same physical cube photographed in arbitrary order and with an
// independent quarter turn on each side must always remain a possible answer.
func scanForTest(_ cube: Cube) -> FaceScan {
    var scan = FaceScan()
    for face in Face.allCases.shuffled(using: &rng) {
        precondition(scan.record(Array(cube.tiles[face.indices])))
        for _ in 0..<Int.random(in: 0..<4, using: &rng) { scan.rotate(face) }
        let saved = scan.cube
        precondition(!scan.record(Array(repeating: face, count: 9)))
        precondition(scan.cube == saved)
    }
    return scan
}
var ambiguous = 0
for target in [.solved] + Pattern.all.map(\.cube) + Move.all.map({ Cube.solved.applying([$0]) }) +
        (0..<150).map({ _ in Cube.solved.applying((0..<25).map { _ in Move.all.randomElement(using: &rng)! }) }) {
    let scan = scanForTest(target)
    var review = scan.review()
    var choices = 0
    while case let .choose(face, _, options) = review {
        let match = Array(target.tiles[face.indices])
        precondition(options.contains(match) && (2...4).contains(options.count) && choices < 6)
        review = review.choosing(match)
        choices += 1
    }
    if choices > 0 { ambiguous += 1 }
    guard case let .ready(result) = review else { fatalError("Rejected a valid cube") }
    precondition(target == result)
}
var retake = scanForTest(.solved)
precondition(!retake.record(Array(repeating: .up, count: 9), replacing: .left))
precondition(retake.record(Array(repeating: .up, count: 9), replacing: .up))
retake.cube.tiles[0] = .left
guard case let .issue(_, fix?) = retake.review(), fix.index == 0, fix.color == .up else { fatalError("Failed to locate a single misread") }
retake.cube.tiles[1] = .left
guard case .issue(_, nil) = retake.review() else { fatalError("Guessed at a non-unique repair") }
print("Reassembled 200 cubes with unordered, independently rotated faces, including \(ambiguous) ambiguous scans. Duplicate, retake and color checks passed.")

// Read the same scramble used in the simulator, with independently held
// quarter-turn angles, a repeated face and gaps between stable observations.
let expected = Cube.solved.applying(Move.parse("R U R' F L2 D' B' R U R'"))
var session = FaceScan()
var timer = SteadyFace()
let sequence: [Face] = [.left, .down, .down, .front, .up, .right, .back]
for (step, face) in sequence.enumerated() {
    let angle = Double(step % 4) * .pi / 2 + 0.22
    let frame = fixture(Array(expected.tiles[face.indices]), center: [109,99], step: 37, angle: angle)
    guard let read = frame.find(), read.reliable, read.tiles[4] == face else { fatalError("Missed \(face)") }
    let now = Double(step) * 2
    precondition(timer.observe(nil, at: now) == nil && timer.progress == 0)
    for tick in 1...5 {
        let frame = tick.isMultiple(of: 2) ? nil : read
        let colors = timer.observe(frame, at: now + Double(tick) * 0.13)
        if tick == 5 {
            guard let colors else { fatalError("Missed face after brief gaps") }
            precondition(session.record(colors) == (step != 2))
        } else { precondition(colors == nil) }
    }
}
guard case let .ready(assembled) = session.review(), assembled == expected else { fatalError("Incorrect grip") }
let playback = try Walkthrough(cube: assembled)
precondition(assembled.applying(playback.moves) == .solved)
print("Passed synthetic frame sequence through capture, rotation matching and 3D playback moves.")

// Verify every 5° including diagonal holds and the seams at quarter turns.
let reference = Array(expected.tiles[Face.front.indices])
let rotations = (0..<4).map { n in (0..<n).reduce(reference) { tiles, _ in FaceScan.clockwise(tiles) } }
for spacing in [22.0, 28.0, 37.0, 42.0] {
    for degrees in stride(from: 0.0, to: 360.0, by: 5.0) {
        let frame = fixture(reference, center: [109,99], step: spacing, angle: degrees * .pi / 180)
        guard let read = frame.find(), read.reliable, rotations.contains(read.tiles)
        else { fatalError("Failed at \(degrees)° with spacing \(spacing)") }
    }
}
let diagonal = fixture(reference, center: [105,110], step: 38, angle: .pi/4).find()!
let shifted = FaceGrid(corners: [diagonal.grid.corners[3]] + diagonal.grid.corners.prefix(3))
let relabeled = FaceReading(grid: shifted, tiles: FaceScan.clockwise(diagonal.tiles), confident: diagonal.confident)
precondition(relabeled.aligned(to: diagonal)?.tiles == diagonal.tiles)
var diagonalHold = SteadyFace()
for i in 0...2 {
    let colors = diagonalHold.observe(i.isMultiple(of: 2) ? diagonal : relabeled, at: Double(i)*0.11)
    precondition(colors == (i == 2 ? diagonal.tiles : nil))
}
print("Passed 288 angles and scales with a center logo, plus diagonal hold checks.")

// Low-contrast stickerless seams and softened edges in warm, uneven light.
// In these images the brightest channel may change by only 2–15 levels per
// pixel. Color segmentation alone joins adjacent stickers of the same color.
func softFace(_ tiles: [Face], size n: Int = 216, center: SamplePoint, step: Double,
              angle: Double, shear: Double, taper: Double, seam: Double = 0.19) -> FaceFinder {
    var pixels = [UInt8](repeating: 255, count: 4*n*n)
    let u = SamplePoint(cos(angle),sin(angle)), v = SamplePoint(-u.y,u.x)
    for i in 0..<(n*n) {
        let p = (SamplePoint(Double(i%n), Double(i/n)) - center) / step
        let y = (p*v).sum() / (1 - 0.65*abs(shear))
        let x = ((p*u).sum() - shear*y) / (1 + taper*y)
        let row = Int(y.rounded()+1), col = Int(x.rounded()+1)
        let dx = abs(x - x.rounded()), dy = abs(y - y.rounded())
        for c in 0..<3 {
            var val = 100 + 14*sin(0.18*Double(i%n) + 0.09*Double(i/n) + Double(c))
            if (0...2).contains(row), (0...2).contains(col) {
                val = Double(pigments[tiles[row*3+col].rawValue][c])
                let gap = max(dx,dy)
                val *= 1 - seam * max(0, (gap - 0.413)/0.087)
                if dx+dy > 0.90 { val *= 0.48 }
                if row == 1 && col == 1 && dx*dx+dy*dy < 0.014 { val = 40 }
            }
            let illumination = (0.92 - Double(i%n)/Double(n)*0.23) * [1.04, 1.0, 0.91][c]
            pixels[4*i+c] = UInt8(clamping: Int(val*illumination))
        }
    }
    for _ in 0..<2 {
        let old = pixels
        for i in n..<(n*n-n) where i % n != 0 && i % n != n-1 {
            for c in 0..<3 {
                let j = i*4+c
                pixels[j] = UInt8((4*Int(old[j])+Int(old[j-4])+Int(old[j+4])+Int(old[j-4*n])+Int(old[j+4*n]))/8)
            }
        }
    }
    return FaceFinder(rgba: pixels, size: n)
}
let stressPoses = [(SamplePoint(90,105),35.0,0.13,0.0,0.0),
                   (SamplePoint(120, 90),40.0, -0.28,0.13,0.03),
                   (SamplePoint(82,114),28.0,0.55,-0.07,0.01),
                   (SamplePoint(98,100),42.0,-0.01,0.0,0.0)]
let stressColors: [[Face]] = Face.allCases.map { Array(repeating: $0, count: 9) }
    + [Array(Pattern.all[0].cube.tiles[Face.front.indices]), [.up,.up,.up,.front,.front,.front,.front,.front,.front],reference]
for (center, step, angle, shear, taper) in stressPoses {
    for stickers in stressColors {
        let photo = softFace(stickers, center: center, step: step, angle: angle, shear: shear, taper: taper)
        guard let read = photo.find(), read.reliable, read.tiles == stickers
        else { fatalError("Failed to separate low contrast stickers for \(stickers)") }
        let offset = center + SamplePoint(step*0.23,-step*0.18)
        precondition(photo.find(near: offset/Double(photo.size))?.tiles == stickers)
    }
}
print("Passed 36 stickerless faces with soft seams, with and without a center hint.")

// Two faces in a frame must be distinguishable with a single tap.
let blueFace = fixture(reference, center:[54,110], step: 27, angle: 0.12)
let yellowTiles = Array(expected.tiles[Face.up.indices])
let yellowFace = fixture(yellowTiles, center:[160,105], step: 28, angle: -0.16)
var pair = blueFace.rgba
for row in 0..<216 {
    let range = (row*216+108)*4..<(row+1)*216*4
    pair.replaceSubrange(range, with: yellowFace.rgba[range])
}
let scene = FaceFinder(rgba: pair, size:216)
precondition(scene.find(near: [0.24,0.51])?.tiles == reference)
precondition(scene.find(near: [0.74,0.49])?.tiles == yellowTiles)
precondition(scene.find(near: [0.08,0.07]) == nil)
func distraction(_ kind: Int, seed: Int) -> FaceFinder {
    let size = 216
    var pixels = [UInt8](repeating:255,count:size*size*4)
    var noise = UInt64(seed)
    for i in 0..<(size*size) {
        let x = i%size, y = i/size
        noise = noise &* 6364136223846793005 &+ 1442695040888963407
        let random = Int(noise >> 56)
        let value: Int
        switch kind {
        case 0: value = 108 + random / (seed + 1)
        case 1: value = x % (seed+21) <= 3 ? 35 : 165
        case 2: value = abs(x - 105) < 55 && abs(y - 109) < 55 ? 51 : 185
        case 3: value = (x/32+y/32) % 2 == 0 ? 25:215
        case 4: value = (x+y) % (seed+4) < 2 ? 30:155
        default: value = (x/(seed+21)+y/(seed+21)) % 2 == 0 ? 172 : 138
        }
        for c in 0..<3 { pixels[4*i+c] = UInt8(clamping:value) }
    }
    return FaceFinder(rgba:pixels,size:size)
}
for kind in 0...5 {
    for seed in [1,3,6,9,13,20] {
        let image = distraction(kind, seed: seed)
        precondition(image.find()?.reliable != true, "Background triggered auto capture")
    }
}
print("Passed adjacent faces, missed tap and 36 negative image checks.")
var duplicateScan = FaceScan()
precondition(!duplicateScan.isDuplicate(reference))
precondition(duplicateScan.record(reference))
for rotated in rotations { precondition(duplicateScan.isDuplicate(rotated)) }
precondition(!duplicateScan.isDuplicate(Array(repeating: .front, count: 9)))
precondition(!duplicateScan.isDuplicate(yellowTiles))
print("Passed rotated duplicate and changed face checks.")

// Brief detector losses, per-sticker glare and natural hand movement can
// happen together. No individual frame in this sequence is fully reliable.
func observation(_ tiles: [Face], ignoring index: Int? = nil, drift: Double = 0) -> FaceReading {
    let grid = FaceGrid(corners: found.grid.corners.map { $0 + SamplePoint(drift, -drift/2) })
    return FaceReading(grid: grid, tiles: tiles, confident: tiles.indices.map { $0 != index })
}
var interrupted = SteadyFace()
for i in 0..<4 {
    var noisy = layout
    noisy[i] = .right
    let sample = observation(noisy, ignoring: i, drift: i.isMultiple(of: 2) ? 0.03 : -0.03)
    let colors = interrupted.observe(sample, at: Double(i)*0.24)
    if i < 3 {
        precondition(colors == nil)
        let savedProgress = interrupted.progress
        precondition(interrupted.observe(nil, at: Double(i)*0.24+0.12) == nil)
        precondition(savedProgress > 0 && interrupted.progress == savedProgress)
    } else { precondition(colors == layout) }
}
var badColor = layout
badColor[1] = .down
var votes = SteadyFace()
for i in 0...3 {
    let colors = votes.observe(observation(i == 1 ? badColor : layout), at: Double(i)*0.11)
    precondition(colors == (i == 3 ? layout : nil))
}
var uncertain = SteadyFace()
for i in 0..<19 {
    let colors = uncertain.observe(observation(i.isMultiple(of: 2) ? layout : badColor), at: Double(i)*0.11)
    precondition(colors == nil)
}
precondition(uncertain.needsHelp)
var switched = SteadyFace()
var other = layout
other[4] = .front
for (i,tiles) in [layout,layout,other,other,other].enumerated() {
    let colors = switched.observe(observation(tiles), at: Double(i)*0.1)
    precondition(colors == (i == 4 ? other : nil), "Mixed readings from different faces")
}
var flicker = SteadyFace()
for (i,tiles) in [layout,other,layout,layout].enumerated() {
    let colors = flicker.observe(observation(tiles), at: Double(i)*0.1)
    precondition(colors == (i == 3 ? layout : nil))
}
var tooFast = SteadyFace()
for i in 0..<3 { precondition(tooFast.observe(found, at: Double(i)*0.02) == nil) }
precondition(tooFast.observe(found, at: 0.65) == nil)
var weak = SteadyFace()
var badGeometry = found
badGeometry.gridReliable = false
for i in 0..<8 { precondition(weak.observe(badGeometry, at: Double(i)*0.12) == nil) }
print("Passed intermittent capture, color votes, center flicker, changed face, timing and geometry checks.")

for color: SIMD3<Double> in [[255,255,209],[254,249,204],[230,222,171],[255,246,108]] {
    precondition(ColorReader.classify(color) == .up)
}
for color: SIMD3<Double> in [[255,255,255],[254,250,237],[236,228,215],[193,180,163],[255,234,208]] {
    precondition(ColorReader.classify(color) == .down)
}
for glare in [0,25,50,65,75] {
    var yellow = ColorReader(), white = ColorReader()
    for i in 0..<100 {
        let reflection = SIMD3<Double>(255,254,250)
        yellow.add(i < glare ? reflection : [254,235,64])
        white.add(i < glare ? reflection : [233,225,210])
    }
    precondition(yellow.result == (.up,true) && white.result == (.down,true))
}
print("Passed washed yellow, warm white and partial flash highlight checks.")

// A bright circular reflection follows hand motion across a yellow and a
// white sticker. The camera must still return their distinct colors.
func withFlash(_ image: FaceFinder, at p: SamplePoint, radius: Double) -> FaceFinder {
    var bytes = image.rgba
    for i in 0..<(image.size*image.size) {
        let dx = Double(i%image.size) - p.x, dy = Double(i/image.size) - p.y
        let falloff = (dx*dx+dy*dy) / (radius*radius)
        guard falloff < 1.5 else { continue }
        let reflection = min(1, (1.5-falloff)*1.5)
        for c in 0..<3 {
            let j = 4*i+c
            bytes[j] = UInt8(clamping: Int(Double(bytes[j]) + reflection*287))
        }
    }
    return FaceFinder(rgba: bytes, size: image.size)
}

let flashTiles: [Face] = [.left,.up,.front,.back,.up,.down,.right,.down,.front]
let flashSource = fixture(flashTiles, center: [110,108], step: 45, angle: 0.12)
let flashCenters = flashSource.find()!.grid.centers
for radius in [7.0,9,11,13,15] {
    for index in [1,4,5,7] {
        for offset in [0.0,2,-2,4,-4,6,-6,8,-8,10,-10] {
            let point = flashCenters[index]*216 + SamplePoint(offset,0)
            let image = withFlash(flashSource, at: point, radius: radius)
            guard let reading = image.find(), reading.reliable, reading.tiles == flashTiles else {
                fatalError("Misread sticker \(index) under a moving highlight")
            }
        }
    }
}
print("Passed 220 synthetic glare frames across yellow and white stickers.")

// A logo can cover most of the center of a warm white cap. Verify the
// orientation-aware rim sample without storing a user's photographs.
let warmWhite = SIMD3<Double>(228, 198, 155)
let warmYellow = SIMD3<Double>(240, 155, 12)
let warmOrange = SIMD3<Double>(220, 65, 16)
precondition(ColorReader.classify(warmWhite) == .down)
precondition(ColorReader.classify(warmYellow) == .up)
precondition(ColorReader.classify(warmOrange) == .left)
let logoTiles: [Face] = [.front,.back,.left,.up,.down,.right,.up,.back,.front]
let logoSource = fixture(logoTiles, center: [108,108], step: 45, angle: -0.15)
var markedImage = logoSource.rgba
for y in 92...124 {
    for x in 92...124 {
        let dx = abs(x-108), dy = abs(y-108)
        let ink = dx+dy < 14 && (dx < 6 || dy < 7)
        let color = ink ? SIMD3<Double>(27,21,15) : warmWhite
        for c in 0..<3 { markedImage[4*(216*y+x)+c] = UInt8(color[c]) }
    }
}
let printedFace = FaceFinder(rgba: markedImage, size:216).find()
precondition(printedFace?.tiles == logoTiles && printedFace?.reliable == true)
for face in [Face.back, .left, .up, .front, .right] {
    var stickers = logoTiles
    stickers[4] = face
    let photo = fixture(stickers, center: [108,108], step:45, angle:-0.15)
    let lit = withFlash(photo, at: [108,108], radius: 15)
    let result = lit.find()
    precondition(result?.tiles == stickers && result?.reliable == true, "Lost color under glare: \(face)")
}
let overexposed = withFlash(logoSource, at: [108,108], radius: 26)
precondition(!overexposed.sample(logoSource.find()!.grid).confident[4])
print("Passed warm colors, dark center logo, saturated-color glare and full clipping checks.")

// Move a highlight over both a corner and the center until it obscures
// nearly the entire sticker. An uncertain result is safer than a false vote.
for face in Face.allCases {
    var stickers = logoTiles
    stickers[2] = face
    stickers[4] = face
    let image = fixture(stickers, center: [108,108], step:45, angle:-0.15)
    let grid = image.find()!.grid
    for index in [2,4] {
        let center = grid.centers[index] * 216
        for radius in [8.0,11,13,14,15,16,17,18,19,20,21,22,23,24] {
            for offset in [-5.0,-2,0,2,5,9] {
                let lit = withFlash(image, at: center + SamplePoint(offset,0), radius:radius)
                let result = lit.sample(grid)
                if result.confident[index] {
                    precondition(result.tiles[index] == face, "Glare caused a false color vote")
                } else {
                    precondition(radius > 11, "Lost a sticker under a small reflection")
                }
            }
        }
    }
}
print("Passed 1,008 moving highlights across all six colors.")

var drift = SteadyFace()
var variation = 0.0
for i in 0..<30 {
    let noisy = observation(layout, drift: i.isMultiple(of: 2) ? 0.007 : -0.007)
    _ = drift.observe(noisy, at: Double(i)*0.11)
    if i == 0 { precondition(drift.overlay == nil) }
    if i >= 10 { variation = max(variation, drift.overlay!.grid.distance(to: found.grid)) }
}
precondition(variation < 0.003, "Display should damp hand tremor")
let locked = drift.overlay!.grid
let track = drift.trackID
_ = drift.observe(observation(layout, drift: 0.17), at:3.3)
precondition(drift.overlay?.grid == locked && drift.trackID == track)
_ = drift.observe(found,at:3.41)
precondition(drift.trackID == track)
_ = drift.observe(observation(layout, drift: 0.05), at:3.52)
precondition(drift.overlay!.grid.corners[0].x > found.grid.corners[0].x + 0.035)
_ = drift.observe(nil, at:4.2)
precondition(drift.overlay == nil)
print("Passed overlay jitter, outlier, movement and release checks.")
