import CoreGraphics
import Foundation
import simd

typealias Vector = SIMD3<Double>

extension Face {
    var pigment: Vector {
        switch self {
        case .up:    [1.0, 0.831, 0.045]
        case .right: [1.0, 0.141, 0.213]
        case .front: [0.055, 0.438, 1.0]
        case .down:  [0.967, 0.982, 1.0]
        case .left:  [1.0, 0.430, 0.06]
        case .back:  [0.02, 0.81, 0.53]
        }
    }
}

struct CubeRenderer {
    var cube: Cube
    var yaw: Double = -0.62
    var pitch: Double = 0.55
    var move: Move?
    var progress: Double = 0
    var zoom: Double = 1

    static let displayCube = Cube.solved.applying(Move.parse("R U R' F L2 D' B' R U R'"))
    private static let positions: [Point3] = (-1...1).flatMap { x in
        (-1...1).flatMap { y in (-1...1).map { z in Point3(x,y,z) } }
    }
    private static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    private static func color(_ c: Vector, _ a: CGFloat = 1) -> CGColor {
        CGColor(colorSpace: space, components: [c.x, c.y, c.z, a])!
    }

    // Project the actual rotating layers. Sorting the slices first keeps the
    // cut plane opaque even when a corner overhangs the stationary pieces.
    func draw(in ctx: CGContext, size: CGSize) {
        let scale = min(size.width, size.height) * 0.198 * zoom
        let center = CGPoint(x: size.width / 2, y: size.height / 2 - scale * 0.15)
        let camera = simd_quatd(angle: pitch, axis: [1,0,0]) * simd_quatd(angle: yaw, axis: [0,1,0])
        let axis = move?.face.normal ?? Point3(0,1,0)
        let turns = move?.turns ?? 1
        let angle = progress * (-.pi / 2) * Double(turns == 3 ? -1 : turns)
        let spin = camera * simd_quatd(angle: angle, axis: Vector(axis))
        let axisDepth = camera.act(Vector(axis)).z
        func project(_ v: Vector) -> CGPoint {
            let lens = scale * 15 / (15 - v.z)
            return CGPoint(x: center.x + v.x * lens, y: center.y - v.y * lens)
        }
        struct Block {
            let p: Point3
            let q: simd_quatd
            let location: Vector
            let depth: Double
        }
        let blocks = Self.positions.map { p -> Block in
            let q = move?.contains(p) == true ? spin : camera
            let v = q.act(Vector(p))
            let d = Double(dot(axis, p)) * (axisDepth >= 0 ? 6 : -6)
            return Block(p: p, q: q, location: v, depth: v.z + d)
        }.sorted { $0.depth < $1.depth }

        ctx.saveGState()
        ctx.setLineJoin(.round)
        for block in blocks {
            let q = block.q, p = block.p, v = block.location
            // A small rounded core fills seams between beveled surfaces.
            ctx.setFillColor(Self.color([0.044,0.048,0.07]))
            let cp = project(v)
            let radius = scale * 0.48 * 15 / (15 - v.z)
            ctx.fillEllipse(in: CGRect(x: cp.x - radius, y: cp.y - radius, width: 2*radius, height: 2*radius))
            for face in Face.allCases {
                let n = q.act(Vector(face.normal))
                let spot = v + n * 0.499
                guard simd_dot(n, Vector(0,0,15) - spot) > 0 else { continue }
                let u = q.act(Vector(face.rightVector))
                let w = q.act(Vector(face.above.normal))
                let corners = [u+w, u-w, -u-w, -u+w]
                func path(_ extent: Double, _ curve: Double, _ height: Double = 0) -> CGPath {
                    let points = corners.map { project(spot + $0 * extent + n * height) }
                    let outline = CGMutablePath()
                    func step(_ i: Int, _ j: Int, _ t: Double) -> CGPoint {
                        let a = points[i % 4], b = points[j % 4]
                        return CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
                    }
                    outline.move(to: step(0,3,curve))
                    for i in 0..<4 {
                        outline.addCurve(to: step(i,i+1,curve),
                                         control1: step(i,i+3,curve*0.41),
                                         control2: step(i,i+1,curve*0.41))
                        outline.addLine(to: step(i+1,i,curve))
                    }
                    outline.closeSubpath()
                    return outline
                }
                let brightness = 0.5 + 0.5 * simd_dot(n, Vector(-0.45,0.78,0.42))
                let body = path(0.5, 0.125)
                let bodyColor = Vector(0.092,0.10,0.133) * (brightness + 0.55)
                let start = project(spot + Vector(-0.22,0.58,0))
                let end = project(spot + Vector(0.24,-0.46,0))
                func gradient(_ shape: CGPath, _ a: Vector, _ b: Vector) {
                    let colors = [Self.color(a),Self.color(b)] as CFArray
                    let g = CGGradient(colorsSpace: Self.space, colors: colors, locations: nil)!
                    ctx.saveGState()
                    ctx.addPath(shape)
                    ctx.clip()
                    ctx.drawLinearGradient(g, start: start, end: end, options: [.drawsBeforeStartLocation,.drawsAfterEndLocation])
                    ctx.restoreGState()
                }
                func stroke(_ shape: CGPath, _ c: CGColor, _ width: Double) {
                    ctx.addPath(shape)
                    ctx.setStrokeColor(c)
                    ctx.setLineWidth(scale * width)
                    ctx.strokePath()
                }
                gradient(body, bodyColor + 0.065, bodyColor * 0.42)
                stroke(body, Self.color([0.025,0.03,0.045]), 0.019)
                guard let i = Sticker.indices[Sticker(position: p, normal: face.normal)] else { continue }
                let swatch = cube.tiles[i].pigment
                let plastic = path(0.442, 0.17, 0.008)
                let occlusion = min(0.06, max(0, -v.y * 0.038))
                let base = swatch * (0.775 + 0.286 * brightness - occlusion)
                let glow = max(0, 0.58 * n.y - 0.18 * n.x + 0.10 * v.y)
                let light = base + (Vector(repeating: 1) - base) * (0.105 + glow * 0.32)
                stroke(plastic, Self.color([0.012,0.018,0.025], 0.92), 0.044)
                // A narrow edge highlight and a wider softbox reflection give
                // the colored caps a curved rim without obscuring the hue.
                gradient(plastic, light, base * 0.90)
                ctx.saveGState()
                ctx.addPath(plastic)
                ctx.clip()
                let glint = 0.08 + 0.16 * max(0, n.y - n.x)
                let highlights = [Self.color([1,1,1], glint), Self.color([1,1,1], 0)] as CFArray
                let reflection = CGGradient(colorsSpace: Self.space, colors: highlights, locations: nil)!
                let highlight = project(spot + Vector(-0.28,0.36,0))
                ctx.drawRadialGradient(reflection, startCenter: highlight, startRadius: 0,
                                       endCenter: highlight, endRadius: scale * 0.61, options: [])
                let rim = path(0.446, 0.17, 0.017)
                ctx.translateBy(x: 0, y: scale * 0.023)
                stroke(rim, Self.color([1,1,1], 0.145 + brightness * 0.2), 0.024)
                ctx.translateBy(x: 0, y: -scale * 0.041)
                stroke(rim, Self.color([0,0,0.12], 0.145), 0.027)
                ctx.restoreGState()
                stroke(plastic, Self.color([1,1,1], 0.13 + brightness * 0.18), 0.016)
            }
        }
        ctx.restoreGState()
    }
}
