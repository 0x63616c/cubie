import SwiftUI

private struct MovingCube: View, Animatable {
    var cursor: Double
    let frames: [Cube]
    let moves: [Move]
    @Binding var pose: CubePose

    nonisolated var animatableData: Double {
        get { cursor }
        set { cursor = newValue }
    }

    var body: some View {
        let at = max(0, min(Int(cursor), moves.count))
        OrbitCube(cube: frames[at], pose: $pose,
                  move: at == moves.count ? nil : moves[at], progress: cursor - Double(at))
    }
}

struct Player: View {
    let plan: Walkthrough
    private let moves: [Move]
    private let frames: [Cube]
    @State private var index = 0
    @State private var playing = false
    @State private var cursor = 0.0
    @State private var turnID: UUID?
    @State private var pose = CubePose.guide
    @State private var showHelp = false
    @State private var playback: Task<Void,Never>?
    @AppStorage("rate") private var rate = 1.0
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase

    init(plan: Walkthrough) {
        self.plan = plan
        let moves = plan.moves
        self.moves = moves
        var frames = [plan.start]
        for m in moves { frames.append(frames.last!.applying([m])) }
        self.frames = frames
    }

    private var finished: Bool { index == moves.count }
    private var title: String {
        var end = 0
        for chapter in plan.chapters {
            end += chapter.moves.count
            if index < end { return chapter.name }
        }
        return plan.pattern?.name ?? (plan.chapters.count == 1 ? plan.chapters[0].name : "Your solve")
    }

    private func guidance(_ example: Pattern, setup: Bool) -> String {
        if setup { return "Match the diagram, then turn the top to set up " + example.name + "." }
        if !finished { return example.hint }
        switch example.stage {
        case .cross: return "Check the yellow corners next."
        case .orient: return "Look for matching corners along the side rows."
        case .corners: return "Check the edges between the matching corners."
        case .edges, .full: return "Line up the top row with the center colors."
        }
    }

    var body: some View {
        Workspace { split in
            VStack(spacing: 0) {
                HStack {
                    RoundTool("xmark", "Close") { dismiss() }
                    Spacer()
                    VStack(spacing: 2) {
                        Text(title).font(.system(size: 21, weight: .bold)).lineLimit(1).minimumScaleFactor(0.75)
                        if let example = plan.pattern {
                            Text(example.alias).foregroundStyle(Color.detail).font(.subheadline.weight(.medium))
                        }
                    }.contentTransition(.opacity)
                    Spacer()
                    RoundTool(pose == .guide ? "square.grid.3x3" : "cube", pose == .guide ? "View from above" : "Reset view") {
                        withAnimation(reduce ? nil : .smooth(duration: 0.46)) { pose = pose == .guide ? .overhead : .guide }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                MovingCube(cursor: cursor, frames: frames, moves: moves, pose: $pose)
                    .padding(.horizontal, 25)
                    .padding(.vertical, split ? 30 : 20)
            }
        } controls: { split, small in
            VStack(spacing: small ? 12 : 21) {
                HStack(spacing: 13) {
                    if let example = plan.pattern {
                        let setup = plan.chapters.count > 1 && index == 0
                        Diagram(pattern: example, grip: setup ? plan.start : nil).frame(width: 66, height: 66)
                        Text(guidance(example, setup: setup))
                            .font(.system(size: 16, weight: .medium)).lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Starting grip").font(.headline)
                            HStack {
                                Circle().fill(Face.up.color).frame(width: 14, height: 14)
                                Text("Yellow up")
                                Circle().fill(Face.front.color).frame(width: 14, height: 14).padding(.leading, 6)
                                Text("Blue front")
                            }.font(.subheadline).foregroundStyle(Color.detail)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 24)
                Divider().padding(.horizontal, 24)
                VStack(spacing: 13) {
                    HStack {
                        Text(finished ? (plan.pattern == nil ? "Solved" : "Case complete") : moves[index].description)
                            .font(.system(size: 17, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.76)
                            .contentTransition(.opacity)
                        Spacer()
                        Text("\(min(index + 1, moves.count)) / \(moves.count)")
                            .monospacedDigit().font(.subheadline.weight(.medium))
                            .foregroundStyle(Color.detail)
                    }.padding(.horizontal, 24)
                    strip
                }
                HStack(spacing: 0) {
                    Button { jump(0) } label: {
                        Image(systemName: "arrow.counterclockwise").font(.system(size: 19, weight: .medium))
                            .frame(maxWidth: 45, minHeight: 48)
                    }.accessibilityLabel("Restart")
                    Spacer(minLength: 0)
                    Button { step(-1) } label: {
                        Image(systemName: "backward.end.fill").font(.system(size: 24))
                            .frame(maxWidth: 46, minHeight: 48)
                    }.disabled(index == 0).opacity(index == 0 ? 0.28 : 1)
                        .accessibilityLabel("Previous move")
                    Spacer(minLength: 0)
                    Button(action: toggle) {
                        Image(systemName: playing ? "pause.fill" : finished ? "arrow.clockwise" : "play.fill")
                            .font(.system(size: 29, weight: .semibold))
                            .contentTransition(.symbolEffect(.replace))
                            .foregroundStyle(.white)
                            .frame(width: small ? 62 : 72, height: small ? 62 : 72)
                            .background(Color.accent.gradient, in: Circle())
                            .shadow(color: .accent.opacity(0.2), radius: 10, y: 6)
                    }.accessibilityLabel(playing ? "Pause" : finished ? "Replay" : "Play")
                    Spacer(minLength: 0)
                    Button { step(1) } label: {
                        Image(systemName: "forward.end.fill").font(.system(size: 24))
                            .frame(maxWidth: 46, minHeight: 48)
                    }.disabled(finished).opacity(finished ? 0.28 : 1)
                        .accessibilityLabel("Next move")
                    Spacer(minLength: 0)
                    Menu {
                        Picker("Speed", selection: $rate) {
                            ForEach([0.5,0.75,1,1.5,2], id: \.self) { value in
                                Text("\(value.formatted())×").tag(value)
                            }
                        }
                    } label: {
                        Text("\(rate.formatted())×")
                            .font(.system(size: 17, weight: .semibold))
                            .frame(maxWidth: 46, minHeight: 48).minimumScaleFactor(0.8)
                    }.accessibilityLabel("Playback speed")
                }
                .padding(.horizontal, split ? 8 : 16)
                .foregroundStyle(Color.ink)
                .buttonStyle(Press())
                Button { stop(); showHelp = true } label: {
                    Label("Move notation", systemImage: "book")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.detail)
                        .frame(minHeight: 38)
                }
            }
            .padding(.top, small ? 18 : 26)
            .padding(.bottom, small ? 0 : 10)
            .frame(maxWidth: 540)
        }
        .sheet(isPresented: $showHelp) { HelpView(notationOnly: true) }
        .onDisappear { stop() }
        .onChange(of: phase) { _, new in if new != .active { stop() } }
        .sensoryFeedback(.selection, trigger: index)
    }

    private var strip: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                HStack(spacing: 7) {
                    ForEach(moves.indices, id: \.self) { i in
                        Button { jump(i) } label: {
                            Text(moves[i].notation)
                                .font(.system(size: 22, weight: .semibold, design: .rounded))
                                .foregroundStyle(i == index ? .white : i < index ? Color.detail : Color.ink)
                                .frame(width: 44, height: 50)
                                .background(i == index ? Color.accent : Color.mist, in: RoundedRectangle(cornerRadius: 14))
                        }
                        .buttonStyle(Press())
                        .accessibilityLabel("Move \(i+1), \(moves[i].description)")
                        .id(i)
                    }
                }
            }
            .contentMargins(.horizontal, 24, for: .scrollContent)
            .scrollIndicators(.hidden)
            .onAppear { reader.scrollTo(min(index, moves.count-1), anchor: .center) }
            .onChange(of: index) { _, i in
                withAnimation(reduce ? nil : .snappy(duration: 0.28)) { reader.scrollTo(min(i,moves.count-1), anchor: .center) }
            }
        }
        .frame(height: 50)
    }

    private func stop() {
        playing = false
        playback?.cancel()
        playback = nil
    }
    private func jump(_ i: Int) {
        stop()
        turnID = nil
        index = i
        cursor = Double(i)
    }
    private func step(_ direction: Int) {
        stop()
        guard turnID == nil else { return }
        animate(to: min(moves.count, max(0, index + direction)), duration: 0.42)
    }

    // The highlighted instruction belongs to the turn in progress. Advance
    // both the text and the move strip only after the layer clicks into place.
    private func animate(to target: Int, duration: Double) {
        let id = UUID()
        turnID = id
        withAnimation(reduce ? nil : .easeInOut(duration: duration)) {
            cursor = Double(target)
        } completion: {
            guard turnID == id else { return }
            turnID = nil
            index = target
            if finished { playing = false }
        }
    }

    private func toggle() {
        if playing { stop(); return }
        if finished { jump(0) }
        playback?.cancel()
        playing = true
        playback = Task { @MainActor in
            defer { if !Task.isCancelled { playing = false } }
            try? await Task.sleep(for: .seconds(0.24 / rate))
            while !Task.isCancelled && !finished {
                if turnID != nil {
                    try? await Task.sleep(for: .milliseconds(50))
                    continue
                }
                let duration = (moves[index].turns == 2 ? 0.67 : 0.47) / rate
                animate(to: index + 1, duration: duration)
                try? await Task.sleep(for: .seconds(duration + 0.38 / rate))
            }
        }
    }
}
