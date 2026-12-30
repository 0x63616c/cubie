import SwiftUI

/// Keep the sticker surfaces visible. The rings show the sampled colors,
/// and the four short strokes outside the stickers follow the detected face.
struct FaceOverlay: View, Animatable {
    private var grid: FaceGrid
    private let tiles: [Face]
    private let saved: Bool

    init(reading: FaceReading, saved: Bool = false) {
        grid = reading.grid
        tiles = reading.tiles
        self.saved = saved
    }

    typealias Coordinate = AnimatablePair<Double, Double>
    typealias Edge = AnimatablePair<Coordinate, Coordinate>

    nonisolated var animatableData: AnimatablePair<Edge, Edge> {
        get {
            let c = grid.corners.map { Coordinate($0.x, $0.y) }
            return .init(Edge(c[0],c[1]), Edge(c[2],c[3]))
        }
        set {
            grid.corners = [newValue.first.first, newValue.first.second,
                            newValue.second.first, newValue.second.second]
                .map { SamplePoint($0.first,$0.second) }
        }
    }

    var body: some View {
        Canvas { context, size in
            let width = size.width
            let points = grid.corners
            var outline = Path()
            for i in points.indices {
                let a = points[(i+1)%4] - points[i]
                let b = points[(i+3)%4] - points[i]
                let corner = points[i] - (a+b)*0.23
                func pixel(_ p: SamplePoint) -> CGPoint { CGPoint(x: p.x*width, y: p.y*width) }
                outline.move(to: pixel(corner + a*0.16))
                outline.addQuadCurve(to: pixel(corner + b*0.16), control: pixel(corner))
            }
            let style = StrokeStyle(lineWidth: 3, lineCap: .round)
            context.stroke(outline, with: .color(.black.opacity(0.4)), style: StrokeStyle(lineWidth: 5, lineCap: .round))
            context.stroke(outline, with: .color(saved ? .green : .white), style: style)
            let radius = min(7, max(3.5, length(points[1] - points[0]) * width * 0.058))
            for (i, p) in grid.centers.enumerated() {
                let dot = Path(ellipseIn: CGRect(x: p.x*width-radius, y: p.y*width-radius,
                                                 width: 2*radius, height: 2*radius))
                context.fill(dot, with: .color(tiles[i].color))
                context.stroke(dot, with: .color(.black.opacity(0.35)), lineWidth: 3)
                context.stroke(dot, with: .color(.white), lineWidth: 1.5)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func length(_ vector: SamplePoint) -> Double { hypot(vector.x, vector.y) }
}

struct ScanTarget: View {
    let point: SamplePoint

    var body: some View {
        GeometryReader { geo in
            Circle().strokeBorder(.white, lineWidth: 2)
                .shadow(color: .black.opacity(0.45), radius: 2)
                .frame(width: 42, height: 42)
                .position(x: point.x*geo.size.width, y: point.y*geo.size.height)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
