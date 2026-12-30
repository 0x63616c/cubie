import SwiftUI

struct FaceChip: View {
    let face: Face
    let cube: Cube
    let current: Bool
    let filled: Bool

    var body: some View {
        Canvas { context, size in
            let w = size.width / 3
            for i in 0..<9 {
                let color = cube.tiles[face.start + i]
                let tile = CGRect(x: CGFloat(i%3)*w, y: CGFloat(i/3)*w, width: w, height: w)
                let shape = Path(roundedRect: tile.insetBy(dx: 0.85, dy: 0.85), cornerRadius: 2)
                context.fill(shape, with: .color(filled || i == 4 ? color.color : .gray.opacity(0.19)))
                if color == .down { context.stroke(shape, with: .color(.black.opacity(0.13)), lineWidth: 0.8) }
            }
        }
        .frame(width: 31, height: 31)
        .frame(maxWidth: 44, minHeight: 44)
        .background(current ? Color.mist : Color.clear, in: .rect(cornerRadius: 13))
        .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(current ? Color.link : .clear, lineWidth: 2))
        .contentShape(Rectangle())
    }
}

private struct StickerGrid: View {
    let tiles: [Face]
    var body: some View {
        Canvas { context, size in
            let side = min(size.width, size.height)
            let cell = side / 3
            let body = Path(roundedRect: CGRect(x: 0, y: 0, width: side, height: side), cornerRadius: cell * 0.26)
            context.fill(body, with: .color(.graphite))
            for i in 0..<9 {
                let rect = CGRect(x: CGFloat(i%3) * cell, y: CGFloat(i/3) * cell, width: cell, height: cell)
                    .insetBy(dx: cell * 0.043, dy: cell * 0.043)
                let sticker = Path(roundedRect: rect, cornerRadius: cell * 0.18)
                let color = tiles[i].color
                context.fill(sticker, with: .linearGradient(Gradient(colors: [color, color.opacity(0.83)]),
                                                          startPoint: rect.origin, endPoint: CGPoint(x: rect.midX, y: rect.maxY)))
                context.stroke(sticker, with: .color(.white.opacity(0.25)), lineWidth: cell * 0.025)
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

struct PhotoStack: View {
    var body: some View {
        GeometryReader { geo in
            let w = min(geo.size.width, geo.size.height)
            ZStack {
                ForEach([Face.right, .up, .front], id: \.self) { side in
                    let offset = side == .right ? -1.0 : side == .up ? 1.0 : 0
                    StickerGrid(tiles: Array(CubeRenderer.displayCube.tiles[side.indices]))
                        .frame(width: w * 0.41, height: w * 0.41)
                        .padding(w * 0.026)
                        .background(.white, in: .rect(cornerRadius: w * 0.06))
                        .shadow(color: .black.opacity(0.18), radius: w * 0.044, y: w * 0.035)
                        .rotationEffect(.degrees(offset * 17))
                        .offset(x: w * 0.176 * offset, y: w * (offset == 0 ? 0.08 : -0.06))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct OrientationPicker: View {
    let options: [[Face]]
    let choose: ([Face]) -> Void

    var body: some View {
        GeometryReader { geo in
            let d = min(geo.size.width, geo.size.height) * 0.42
            LazyVGrid(columns: [GridItem(.fixed(d), spacing: 12), GridItem(.fixed(d))], spacing: 12) {
                ForEach(options.indices, id: \.self) { i in
                    Button { choose(options[i]) } label: {
                        StickerGrid(tiles: options[i]).frame(width: d, height: d)
                    }
                    .buttonStyle(Press())
                    .accessibilityLabel("Option \(i + 1), " + options[i].map(\.colorName).joined(separator: ", "))
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
