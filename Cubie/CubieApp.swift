import SwiftUI

@main struct CubieApp: App {
    var body: some Scene {
        WindowGroup {
            Home()
                .foregroundStyle(Color.ink)
                .tint(.link)
                .background { WindowAppearance() }
        }
    }
}

private enum Panel: String, Identifiable {
    case settings, history, moves
    var id: String { rawValue }
}

private enum CaptureRoute: String, Identifiable {
    case scan, manual
    var id: String { rawValue }
}

struct Recent: Codable, Identifiable {
    var id = UUID()
    var date = Date()
    let cube: Cube
}

struct Home: View {
    @State private var pose = CubePose()
    @State private var panel: Panel?
    @State private var capture: CaptureRoute?
    @State private var showLibrary = false
    @State private var player: Walkthrough?
    @State private var pending: Walkthrough?
    @State private var ready = false
    @AppStorage("history") private var history = Data()
    @Environment(\.accessibilityReduceMotion) private var reduce
    private var recent: [Recent] { (try? JSONDecoder().decode([Recent].self, from: history)) ?? [] }

    var body: some View {
        NavigationStack {
            Workspace { split in
                VStack(spacing: 0) {
                    HStack(spacing: 10) {
                        Text("Cubie").lineLimit(1).minimumScaleFactor(0.72).font(.system(size: 37, weight: .bold, design: .rounded)).tracking(-1.3)
                        Spacer(minLength: 2)
                        RoundTool("clock.arrow.circlepath", "Recent cubes") { panel = .history }
                        RoundTool("gearshape", "Settings") { panel = .settings }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                    OrbitCube(cube: CubeRenderer.displayCube, pose: $pose, move: Move(.up),
                              progress: ready || reduce ? 0.2 : -0.12, home: true)
                        .padding(.top, 10)
                        .padding(.bottom, split ? 46 : 21)
                        .padding(.horizontal, split ? 12 : 22)
                    if !split { actions.padding(.bottom, 12) }
                }
            } controls: { split, compact in
                VStack(alignment: .leading, spacing: compact ? 10 : 17) {
                    if split {
                        actions
                        Divider().padding(.horizontal, 22)
                    }
                    Text("Learn & practice")
                        .font(.system(size: compact ? 21 : 24, weight: .bold))
                        .tracking(-0.5)
                        .padding(.horizontal, 23)
                    if split && !compact {
                        VStack(spacing: 8) {
                            ForEach(Lesson.allCases, id: \.self) { lesson in
                                lessonButton(lesson, row: true, compact: false)
                            }
                        }
                        .padding(.horizontal, 16)
                    } else {
                        HStack(spacing: 9) {
                            ForEach(Lesson.allCases, id: \.self) { lesson in
                                lessonButton(lesson, row: false, compact: compact)
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }
                .frame(maxWidth: 540)
                .padding(.top, compact ? 16 : 23)
                .padding(.bottom, compact ? 12 : 16)
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $showLibrary) {
                CaseLibrary { player = $0 }
            }
            .onAppear { withAnimation(reduce ? nil : .smooth(duration: 0.86)) { ready = true } }
        }
        .sheet(item: $panel, onDismiss: {
            if let pending { player = pending; self.pending = nil }
        }) { panel in
            Group {
                switch panel {
                case .settings: SettingsView()
                case .history: HistoryView(recent: recent, clear: { history = Data() }, open: open)
                case .moves: MoveGuide()
                }
            }.foregroundStyle(Color.ink).presentationDragIndicator(.visible)
        }
        .fullScreenCover(item: $capture, onDismiss: {
            if let pending { player = pending; self.pending = nil }
        }) { route in
            CaptureView(manual: route == .manual) { plan in
                let unique = recent.filter { $0.cube != plan.start }
                history = (try? JSONEncoder().encode([Recent(cube: plan.start)] + unique.prefix(19))) ?? history
                pending = plan
                capture = nil
            }
            .foregroundStyle(Color.ink)
        }
        .fullScreenCover(item: $player) { plan in
            Player(plan: plan).foregroundStyle(Color.ink)
        }
    }

    private var actions: some View {
        VStack(spacing: 5) {
            PrimaryButton("Scan cube", symbol: "camera.viewfinder") { capture = .scan }
            Button { capture = .manual } label: {
                Label("Enter manually", systemImage: "square.grid.3x3")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.ink.opacity(0.84)).frame(height: 44)
            }.buttonStyle(Press())
        }
        .padding(.horizontal, 22)
        .frame(maxWidth: 470)
    }

    private enum Lesson: String, CaseIterable {
        case moves = "Moves", practice = "Try a solve", patterns = "Patterns"
        var subtitle: String {
            switch self {
            case .moves: "Turn by turn"
            case .practice: "Six guided turns"
            case .patterns: "31 last-layer cases"
            }
        }
    }

    private func lessonButton(_ lesson: Lesson, row: Bool, compact: Bool) -> some View {
        let size: CGFloat = compact ? 49 : row ? 60 : 69
        return Button {
            switch lesson {
            case .moves: panel = .moves
            case .practice: player = Walkthrough(practice: Move.parse("R U R' F2 U' R2"))
            case .patterns: showLibrary = true
            }
        } label: {
            let layout = row ? AnyLayout(HStackLayout(spacing: 16)) : AnyLayout(VStackLayout(spacing: 8))
            layout {
                Group {
                    switch lesson {
                    case .moves:
                        CubeArt(cube: .solved, move: Move(.right), progress: 0.34, yaw: -0.58, pitch: 0.43)
                    case .practice:
                        CubeArt(cube: CubeRenderer.displayCube, yaw: -0.65, pitch: 0.55)
                    case .patterns:
                        Diagram(pattern: Pattern.all[0])
                    }
                }.frame(width: size, height: size)
                VStack(alignment: .leading, spacing: 3) {
                    Text(lesson.rawValue)
                        .font(.system(size: row ? 17 : 15, weight: .semibold))
                        .lineLimit(1).minimumScaleFactor(0.75)
                    if row {
                        Text(lesson.subtitle).font(.subheadline).foregroundStyle(Color.detail)
                    }
                }
                if row {
                    Spacer(minLength: 1)
                    Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(Color.detail)
                }
            }
            .padding(.horizontal, row ? 15 : 3)
            .padding(.vertical, compact ? 10 : 14)
            .frame(maxWidth: .infinity)
            .background(Color.mist, in: .rect(cornerRadius: 21))
        }.buttonStyle(Press())
    }

    private func open(_ plan: Walkthrough) {
        pending = plan
        panel = nil
    }
}
