import SwiftUI

// Bird's-eye diagrams: the strip below the grid is the row facing the solver.
struct Diagram: View {
    let pattern: Pattern
    var rotation = 0
    var grip: Cube? = nil
    var body: some View {
        Canvas { context, size in
            let s = min(size.width, size.height)
            let unit = s / 4
            let tiles = (grip ?? pattern.cube).tiles
            let muted = Color(red: 0.76, green: 0.795, blue: 0.862)
            let yellow = Color(red: 1, green: 0.78, blue: 0.01)
            func paint(_ rect: CGRect, _ c: Color, _ radius: Double) {
                context.fill(Path(roundedRect: rect, cornerRadius: radius), with: .color(c))
            }
            context.translateBy(x: size.width/2, y: size.height/2)
            for i in 0..<9 {
                let edgeOnly = pattern.stage == .cross && [0,2,6,8].contains(i)
                let x = CGFloat(i % 3) - 1.5, y = CGFloat(i / 3) - 1.5
                let tile = CGRect(x: x*unit, y: y*unit, width: unit, height: unit)
                let color = edgeOnly ? muted.opacity(0.52) : tiles[i] == .up ? yellow : muted
                paint(tile.insetBy(dx: unit*0.046, dy: unit*0.046), color, unit*0.158)
            }
            for side in Face.sides {
                for i in 0...2 {
                    let color = tiles[side.start + i]
                    let rect = CGRect(x: (CGFloat(i) - 1.45) * unit, y: 1.61*unit,
                                      width: unit*0.90, height: unit*0.32)
                    if !pattern.stage.isOLL {
                        paint(rect, color.color, unit*0.1)
                    } else if color == .up && pattern.stage != .cross {
                        paint(rect, yellow, unit*0.1)
                    }
                }
                context.rotate(by: .degrees(-90))
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .rotationEffect(.degrees(Double(rotation * 90)))
        .accessibilityHidden(true)
    }
}

struct CaseTile: View {
    let pattern: Pattern
    var compact = false
    var rotation = 0
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 0) {
                Diagram(pattern: pattern, rotation: rotation)
                    .padding(.horizontal, compact ? 13 : 16)
                    .padding(.top, compact ? 13 : 15)
                    .padding(.bottom, 9)
                Text(pattern.name)
                    .font(.system(size: compact ? 15 : 16, weight: .semibold))
                    .foregroundStyle(Color.ink)
                    .lineLimit(1).minimumScaleFactor(0.75)
                Text(pattern.alias)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.detail)
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .padding(.top, 2)
                    .padding(.bottom, 15)
            }
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity)
            .background(Color.mist, in: RoundedRectangle(cornerRadius: 23, style: .continuous))
        }
        .buttonStyle(Press())
    }
}

struct CaseLibrary: View {
    let select: (Walkthrough) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var pll = false
    @State private var rotation = 0
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        GeometryReader { geo in
            let fold = geo.fold
            let size = geo.size
            if let fold, fold.width > fold.height {
                VStack(spacing: fold.height) {
                    collection(pll: false).frame(height: fold.minY)
                    collection(pll: true).frame(height: size.height - fold.maxY)
                }
            } else if fold != nil || size.width >= 720 {
                let left = fold?.minX ?? size.width / 2
                let right = fold?.maxX ?? left
                HStack(spacing: right - left) {
                    collection(pll: false).frame(width: left)
                    collection(pll: true).frame(width: size.width - right)
                }
            } else {
                VStack(spacing: 12) {
                    header("Patterns", back: true, rotate: true)
                    Picker("Stage", selection: $pll) {
                        Text("Yellow face · OLL").tag(false)
                        Text("Side rows · PLL").tag(true)
                    }.pickerStyle(.segmented).padding(.horizontal, 20)
                    contents(pll: pll)
                }
            }
        }
        .background(.white)
        .toolbar(.hidden, for: .navigationBar)
    }

    private func header(_ title: String, back: Bool, rotate: Bool) -> some View {
        HStack {
            if back { RoundTool("chevron.left", "Back") { dismiss() } }
            else { Color.clear.frame(width: 46, height: 46) }
            Spacer(minLength: 0)
            Text(title).font(.headline).lineLimit(1).minimumScaleFactor(0.78)
            Spacer(minLength: 0)
            if rotate {
                RoundTool("rotate.right", "Rotate diagrams") {
                    withAnimation(reduce ? nil : .snappy) { rotation += 1 }
                }
            } else { Color.clear.frame(width: 46, height: 46) }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
    }

    private func collection(pll: Bool) -> some View {
        VStack(spacing: 8) {
            header(pll ? "Side rows · PLL" : "Yellow face · OLL", back: !pll, rotate: pll)
            contents(pll: pll)
        }
    }

    private func contents(pll: Bool) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                ForEach(Stage.allCases.filter { $0.isOLL != pll }, id: \.self) { stage in
                    VStack(alignment: .leading, spacing: 14) {
                        Text(stage.rawValue).font(.title3.bold())
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 98, maximum: 150), spacing: 10)],
                                  alignment: .leading, spacing: 12) {
                            ForEach(Pattern.all.filter { $0.stage == stage }) { item in
                                CaseTile(pattern: item, compact: true, rotation: rotation) {
                                    select(Walkthrough(item, rotation: rotation))
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .scrollIndicators(.hidden)
        .id(pll)
    }
}
