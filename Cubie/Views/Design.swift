import SwiftUI

extension Color {
    private static func adaptive(_ light: UIColor, _ dark: UIColor) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }
    static let surface = adaptive(.white, .black)
    static let graphite = Color(red: 0.069, green: 0.088, blue: 0.15)
    static let ink = adaptive(UIColor(graphite), .white)
    static let link = adaptive(UIColor(accent), UIColor(red: 0.38, green: 0.67, blue: 1, alpha: 1))
    static let neutralTile = adaptive(UIColor(red: 0.76, green: 0.795, blue: 0.862, alpha: 1),
                                      UIColor(white: 0.33, alpha: 1))
    static let seam = adaptive(.clear, UIColor(white: 1, alpha: 0.15))
    static let detail = adaptive(UIColor(red: 0.345, green: 0.37, blue: 0.46, alpha: 1),
                                 UIColor(white: 0.71, alpha: 1))
    static let accent = Color(red: 0.105, green: 0.345, blue: 0.984)
    static let mist = adaptive(UIColor(red: 0.945, green: 0.953, blue: 0.976, alpha: 1),
                               UIColor(white: 0.105, alpha: 1))
}

extension Face {
    var color: Color { Color(red: pigment.x, green: pigment.y, blue: pigment.z) }
}

struct Studio: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        if scheme == .dark {
            Color.black.ignoresSafeArea()
        } else {
            light.ignoresSafeArea()
        }
    }

    private var light: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.967, green: 0.977, blue: 1),
                                    Color(red: 0.85, green: 0.90, blue: 1),
                                    Color(red: 0.952, green: 0.961, blue: 1)],
                           startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [.white.opacity(0.95), .white.opacity(0)],
                           center: UnitPoint(x: 0.22, y: 0.29), startRadius: 10, endRadius: 335)
        }
    }
}

struct RoundTool: View {
    let icon: String
    let name: String
    let action: () -> Void
    init(_ icon: String, _ name: String, action: @escaping () -> Void) {
        self.icon = icon
        self.name = name
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(Color.ink)
                .frame(width: 46, height: 46)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: Circle())
        .accessibilityLabel(name)
    }
}

struct Press: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduce
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.8 : 1)
            .scaleEffect(!reduce && configuration.isPressed ? 0.964 : 1)
            .animation(.snappy(duration: 0.18), value: configuration.isPressed)
    }
}

struct PrimaryButton: View {
    let title: String
    let symbol: String?
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled
    init(_ title: String, symbol: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let symbol { Image(systemName: symbol).font(.system(size: 21, weight: .semibold)) }
                Text(title).font(.system(size: 19, weight: .semibold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 58)
            .background(LinearGradient(colors: [Color(red: 0.185, green: 0.425, blue: 1), .accent],
                                       startPoint: .top, endPoint: .bottom), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.2), lineWidth: 1))
            .shadow(color: .accent.opacity(0.22), radius: 12, y: 7)
            .opacity(enabled ? 1 : 0.45)
        }.buttonStyle(Press())
    }
}

struct Paper: View {
    var body: some View {
        UnevenRoundedRectangle(topLeadingRadius: 36, topTrailingRadius: 36, style: .continuous)
            .fill(Color.surface)
            .overlay(alignment: .top) {
                Rectangle().fill(Color.seam).frame(height: 0.5).padding(.horizontal, 22)
            }
            .shadow(color: Color.black.opacity(0.045), radius: 22, y: -6)
            .ignoresSafeArea(edges: .bottom)
    }
}

struct CubeArt: View, Animatable {
    let cube: Cube
    var move: Move? = nil
    var progress: Double = 0
    var yaw: Double
    var pitch: Double
    var zoom: Double = 0.94
    nonisolated var animatableData: AnimatablePair<AnimatablePair<Double,Double>,AnimatablePair<Double,Double>> {
        get { .init(.init(yaw, pitch), .init(progress, zoom)) }
        set {
            yaw = newValue.first.first
            pitch = newValue.first.second
            progress = newValue.second.first
            zoom = newValue.second.second
        }
    }
    var body: some View {
        Canvas { context, size in
            let renderer = CubeRenderer(cube: cube, yaw: yaw, pitch: pitch, move: move,
                                        progress: progress, zoom: zoom)
            context.withCGContext { renderer.draw(in: $0, size: size) }
        }
    }
}

struct CubePose: Equatable {
    var yaw: Double = -0.65
    var pitch: Double = 0.56
    static let overhead = CubePose(yaw: 0, pitch: .pi / 2)
    static let guide = CubePose(yaw: -0.49, pitch: 0.71)
}

struct OrbitCube: View {
    let cube: Cube
    @Binding var pose: CubePose
    var move: Move? = nil
    var progress: Double = 0
    var home = false
    @GestureState private var drag: CGSize = .zero
    @Environment(\.accessibilityReduceMotion) private var reduce

    private func adjusted(_ delta: CGSize) -> CubePose {
        CubePose(yaw: pose.yaw + delta.width / 124,
                 pitch: min(.pi/2, max(-.pi/2, pose.pitch + delta.height / 126)))
    }

    var body: some View {
        GeometryReader { geo in
            let d = min(geo.size.width, geo.size.height)
            let position = adjusted(drag)
            ZStack {
                Ellipse().fill(Color.graphite.opacity(0.22)).frame(width: d*0.57, height: d*0.065)
                    .blur(radius: d*0.041)
                    .offset(y: d * 0.483)
                CubeArt(cube: cube, move: move, progress: progress, yaw: position.yaw,
                        pitch: position.pitch, zoom: position == .overhead ? 1.28 : 0.94)
                    .shadow(color: .black.opacity(0.08), radius: d*0.048, x: d*0.012, y: d*0.042)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 4)
                .updating($drag) { v, state, _ in state = v.translation }
                .onEnded { v in pose = adjusted(v.translation) })
            .onTapGesture(count: 2) {
                withAnimation(reduce ? nil : .smooth(duration: 0.42)) { pose = home ? CubePose() : .guide }
            }
        }
        .accessibilityElement()
        .accessibilityLabel("3D cube")
        .accessibilityHint("Drag to rotate. Double tap to reset the view.")
        .accessibilityAction { pose = home ? CubePose() : .guide }
    }
}

// Split at the fold when present. Otherwise choose the arrangement from the
// actual content area, which can be much smaller than either physical display.
struct Workspace<StageView: View, Controls: View>: View {
    @ViewBuilder var stage: (Bool) -> StageView
    @ViewBuilder var controls: (Bool, Bool) -> Controls

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let fold = geo.fold
            let horizontalFold = fold.map { $0.width > $0.height } ?? false
            let split = !horizontalFold && (fold != nil || (size.width >= 560 && size.width > 1.05 * size.height))
            if split {
                let start = fold?.minX ?? size.width * 0.515
                let end = fold?.maxX ?? start
                HStack(spacing: max(0, end - start)) {
                    stage(true).frame(width: max(0, start))
                    panel(height: size.height, inset: size.width < 730 ? 8 : 18)
                        .frame(width: max(0, size.width - end))
                }
            } else if let fold, horizontalFold {
                VStack(spacing: fold.height) {
                    stage(true).frame(height: max(0, fold.minY))
                    panel(height: max(0, size.height - fold.maxY), inset: 8)
                }
            } else {
                let compact = size.height < 710 || size.width < 370
                let minimum = min(260, max(165, size.height * 0.39))
                VStack(spacing: 0) {
                    stage(false).frame(maxWidth: .infinity, minHeight: minimum, maxHeight: .infinity)
                    ViewThatFits(in: .vertical) {
                        controls(false, compact).fixedSize(horizontal: false, vertical: true)
                        ScrollView { controls(false, true) }.scrollBounceBehavior(.basedOnSize)
                    }
                    .frame(maxWidth: .infinity)
                    .background { Paper() }
                }
            }
        }
        .background { Studio() }
    }

    private func panel(height: CGFloat, inset: CGFloat) -> some View {
        ScrollView {
            controls(true, height < 485)
                .frame(maxWidth: 470)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: max(0, height - inset * 2))
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Color.surface)
        .clipShape(.rect(cornerRadius: 32))
        .overlay(RoundedRectangle(cornerRadius: 32).strokeBorder(Color.seam, lineWidth: 0.75))
        .shadow(color: Color.black.opacity(0.06), radius: 16, y: 6)
        .padding(.vertical, inset)
        .padding(.horizontal, inset)
        .frame(height: height)
    }

}

extension GeometryProxy {
    var fold: CGRect? {
        if #available(iOS 27.1, *) {
            return reservedRegions(kind: .division).first {
                let r = $0.frame
                return r.width > r.height
                    ? r.minY > 180 && size.height - r.maxY > 180
                    : r.minX > 235 && size.width - r.maxX > 235
            }?.frame
        }
        return nil
    }
}
