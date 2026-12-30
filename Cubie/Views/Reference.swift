import SwiftUI

struct HelpView: View {
    var notationOnly = false
    var scanning = false
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                if !notationOnly {
                    Section("Your cube") {
                        Text("Start with any face. Keep all nine stickers in view until its grid fills in.")
                        Text("Turn the whole cube without twisting a layer. Cubie uses the centers to identify faces, so any side can be on top.")
                        Text("If two arrangements fit, hold the colors shown in front and on top. Tap the grid that matches.")
                        Text("Tap the center sticker if the dots miss. Use the lightning bolt in dim light. Tilt the cube slightly to avoid glare.")
                        Text("Use the shutter or choose up to six pictures from Photos, one per face.")
                        Text("Tap a scanned face to edit it. Choose a color, then tap the sticker to change it.")
                    }
                }
                if !notationOnly && !scanning {
                    Section("Recognize a case") {
                        Text("If only the last layer remains, open Patterns and match the yellow stickers.")
                        Text("Look straight down at yellow. The strip below each diagram faces you. Gray stickers can be any other color.")
                        Text("Use OLL to make the top yellow, then PLL to line up the sides. Match the blocks of color on the sides, even if the colors themselves differ.")
                        Text("Drag the cube to inspect it. Double-tap to reset. Tap a move to go to the position just before that turn.")
                    }
                }
                if !scanning {
                    Section("Face turns") {
                        Text("Turn clockwise as you look directly at the named face. Keep holding the cube the same way throughout.")
                        ForEach(Face.allCases, id: \.self) { face in
                            LabeledContent(face.name + " face", value: face.letter)
                        }
                        LabeledContent("Counterclockwise", value: "′")
                        LabeledContent("Half turn", value: "2")
                    }
                    Section("Layers") {
                        LabeledContent("Middle slice, same direction as L", value: "M")
                        LabeledContent("Both right layers together", value: "r")
                    }
                }
            }
            .pureBlackList()
            .navigationTitle(scanning ? "How to scan" : notationOnly ? "Move notation" : "Cubie guide")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                }
            }
        }
    }
}

struct HistoryView: View {
    let recent: [Recent]
    let clear: () -> Void
    let open: (Walkthrough) -> Void
    @State private var confirm = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(recent) { item in
                Button {
                    Task {
                        if let plan = try? await Task.detached(operation: { try Walkthrough(cube: item.cube) }).value {
                            open(plan)
                        }
                    }
                } label: {
                    HStack(spacing: 16) {
                        CubeArt(cube: item.cube, yaw: -0.64, pitch: 0.56).frame(width: 68, height: 68)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.cube.firstTwoSolved ? "Last layer" : "Full cube").font(.headline).foregroundStyle(Color.ink)
                            Text(item.date.formatted(date: .abbreviated, time: .shortened)).font(.subheadline).foregroundStyle(Color.detail)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(Color.detail)
                    }
                }
            }
            .overlay {
                if recent.isEmpty {
                    ContentUnavailableView("No recent cubes", systemImage: "clock.arrow.circlepath",
                                           description: Text("Cubes you scan or enter appear here."))
                }
            }
            .pureBlackList()
            .navigationTitle("Recent cubes")
            .toolbar {
                if !recent.isEmpty {
                    ToolbarItem(placement: .cancellationAction) { Button("Clear", role: .destructive) { confirm = true } }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                }
            }
            .confirmationDialog("Remove all cubes from your history?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Clear history", role: .destructive, action: clear)
            }
        }
    }
}

struct MoveGuide: View {
    @State private var face = Face.right
    @State private var turns = 1
    @State private var progress = 0.0
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduce

    private var move: Move { Move(face, turns) }
    private var pose: CubePose {
        switch face {
        case .up: CubePose(yaw: -0.4, pitch: 0.86)
        case .down: CubePose(yaw: -0.4, pitch: -0.86)
        case .back: CubePose(yaw: .pi - 0.42, pitch: 0.35)
        case .left: CubePose(yaw: 0.9, pitch: 0.42)
        case .right: CubePose(yaw: -0.9, pitch: 0.42)
        case .front: CubePose(yaw: -0.4, pitch: 0.4)
        }
    }
    var body: some View {
        Workspace { _ in
            VStack {
                HStack {
                    RoundTool("xmark", "Close") { dismiss() }
                    Spacer()
                    Text("Moves").font(.title3.bold())
                    Spacer()
                    Color.clear.frame(width: 46, height: 46)
                }
                .padding(.horizontal, 16).padding(.top, 16)
                CubeArt(cube: .solved, move: move, progress: progress, yaw: pose.yaw, pitch: pose.pitch)
                    .padding(18)
            }
        } controls: { _, _ in
            VStack(spacing: 17) {
                Text(move.description).font(.headline)
                Picker("Face", selection: $face) {
                    ForEach(Face.allCases, id: \.self) { side in
                        Text(side.letter).tag(side)
                    }
                }.pickerStyle(.segmented)
                Picker("Turn", selection: $turns) {
                    ForEach([1,3,2], id: \.self) { n in
                        Text(Move(face,n).notation).tag(n)
                    }
                }.pickerStyle(.segmented)
                Text("Read the direction while looking straight at the named face.")
                    .multilineTextAlignment(.center).foregroundStyle(Color.detail).font(.subheadline)
                PrimaryButton(progress == 0 ? "Show turn" : "Undo turn", symbol: progress == 0 ? "play.fill" : "arrow.uturn.backward") {
                    withAnimation(reduce ? nil : .easeInOut(duration: 0.8)) { progress = 1 - progress }
                }
            }
            .onChange(of: move) { progress = 0 }
            .padding(22)
        }
    }
}
