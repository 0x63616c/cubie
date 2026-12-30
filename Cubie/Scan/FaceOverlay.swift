import SwiftUI

struct FaceOverlay: View {
    var grid: FaceGrid
    let colors: [Face]?
    var adjusted: ((FaceGrid) -> Void)?
    @Namespace private var space

    var body: some View {
        GeometryReader { geo in
            let size = geo.size.width
            Canvas { context, _ in
                let points = grid.centers.map { CGPoint(x: $0.x * size, y: $0.y * size) }
                var lines = Path()
                for i in 0...2 {
                    lines.move(to: points[i])
                    lines.addLine(to: points[6+i])
                    lines.move(to: points[i*3])
                    lines.addLine(to: points[i*3+2])
                }
                context.stroke(lines, with: .color(.black.opacity(0.32)), lineWidth: 3)
                context.stroke(lines, with: .color(.white.opacity(0.85)), lineWidth: 1.5)
                for (i,p) in points.enumerated() {
                    let dot = Path(ellipseIn: CGRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12))
                    context.fill(dot, with: .color(colors?[i].color ?? .white))
                    context.stroke(dot, with: .color(.white), lineWidth: 2)
                }
            }.allowsHitTesting(false)
            if let adjusted {
                ForEach(0..<4, id: \.self) { i in
                    let p = grid.corners[i]
                    Circle().strokeBorder(.white, lineWidth: 3)
                        .background(Color.accent.opacity(0.35), in: Circle())
                        .shadow(radius: 3)
                        .frame(width: 25,height: 25)
                        .frame(width: 44,height: 44)
                        .contentShape(Circle())
                        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named(space))
                            .onChanged { value in
                                var next = grid
                                let x = max(0.01, min(0.99, value.location.x/size))
                                let y = max(0.01, min(0.99, value.location.y/size))
                                next.corners[i] = SamplePoint(x,y)
                                if next.usable { adjusted(next) }
                            })
                        .position(x: p.x * size, y: p.y * size)
                }
            }
        }.coordinateSpace(name: space)
    }
}
