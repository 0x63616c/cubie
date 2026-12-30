import AVFoundation
import PhotosUI
import SwiftUI

private enum EntryMode { case camera, library, edit, adjust, review }

struct CaptureView: View {
    let manual: Bool
    let open: (Walkthrough) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("autoCapture") private var automatic = true
    @State private var scan = FaceScan()
    @State private var review: ScanReview?
    @State private var pose = CubePose.guide
    @State private var face = Face.front
    @State private var replacing: Face?
    @State private var paint = Face.up
    @State private var mode: EntryMode
    @State private var camera = PhotoCamera()
    @State private var cameraReady = false
    @State private var captured: UIImage?
    @State private var photos = [Face: (UIImage, FaceGrid)]()
    @State private var picking = false
    @State private var selection = [PhotosPickerItem]()
    @State private var queue = [PhotosPickerItem]()
    @State private var busy = false
    @State private var error: String?
    @State private var uncertain: FaceReading?
    @State private var showHelp = false
    @State private var task: Task<Void,Never>?
    @State private var reading: FaceReading?
    @State private var grid = FaceGrid.standard
    @State private var hold = SteadyFace()
    @State private var progress = 0.0
    @State private var captureCount = 0
    @State private var lastSaved: Face?

    init(manual: Bool, open: @escaping (Walkthrough) -> Void) {
        self.manual = manual
        self.open = open
        _mode = State(initialValue: manual ? .edit : .camera)
    }

    private static let cameraAvailable = AVCaptureDevice.default(for: .video) != nil
    private var activeMode: EntryMode { manual ? .edit : Self.cameraAvailable ? .camera : .library }
    private var layoutAnimation: Animation? { reduce ? nil : .snappy(duration: 0.28) }
    private var needsCamera: Bool {
        mode == .camera && !showHelp && !picking && scenePhase == .active && selection.isEmpty && queue.isEmpty
    }
    private var center: Face? {
        guard let reading, reading.reliable else { return nil }
        return reading.tiles[4]
    }
    private var focused: Face? {
        switch mode {
        case .edit: face
        case .review:
            if case let .choose(side, _, _) = review { side } else { nil }
        default: replacing ?? center ?? (scan.remaining.count == 1 ? scan.remaining.first : nil)
        }
    }
    private var assembled: Cube? {
        if case let .ready(result) = review { return result }
        return nil
    }
    private var suggestion: Correction? {
        if case let .issue(_, correction) = review { return correction }
        return nil
    }

    var body: some View {
        Workspace { split in
            VStack(spacing: 0) {
                toolbar
                prompt
                    .font(.system(size: 17, weight: .semibold))
                    .lineLimit(1).minimumScaleFactor(0.77)
                    .padding(.horizontal, 8)
                    .padding(.vertical, split ? 18 : 12)
                GeometryReader { area in
                    let side = max(0, min(area.size.width, area.size.height, 510))
                    stage.frame(width: side, height: side)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .transition(.opacity)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 18)
            }
        } controls: { split, compact in
            VStack(spacing: compact ? 10 : 17) {
                faceStrip
                if split { Divider().padding(.vertical, 3) }
                controls
            }
            .padding(.horizontal, split || compact ? 12 : 20)
            .padding(.vertical, compact ? 13 : 22)
            .frame(maxWidth: 440)
        }
        .background(Color.surface)
        .disabled(busy)
        .animation(layoutAnimation, value: mode)
        .animation(layoutAnimation, value: scan.saved.count)
        .sensoryFeedback(.selection, trigger: paint)
        .sensoryFeedback(.success, trigger: captureCount)
        .overlay { if busy { ProgressView().padding(20).background(.regularMaterial, in: Circle()) } }
        .sheet(isPresented: $showHelp) { HelpView(scanning: true) }
        .task(id: needsCamera) {
            guard needsCamera else { camera.stop(); cameraReady = false; resetTracking(); return }
            let ready = await camera.start()
            guard !Task.isCancelled else { return }
            cameraReady = ready
            if !ready { mode = .library }
        }
        .onDisappear { camera.stop(); task?.cancel() }
        .photosPicker(isPresented: $picking, selection: $selection,
                      maxSelectionCount: replacing == nil ? max(1, scan.remaining.count) : 1,
                      selectionBehavior: .ordered, matching: .images)
        .onChange(of: selection) { _, items in
            guard !items.isEmpty else { return }
            queue = items
            selection = []
            loadNext()
        }
        .confirmationDialog("Which color is in the center?",
                            isPresented: .init(get: { uncertain != nil }, set: { if !$0 { uncertain = nil } }),
                            titleVisibility: .visible, presenting: uncertain) { result in
            ForEach(replacing.map { [$0] } ?? scan.remaining, id: \.self) { side in
                Button(side.colorName) {
                    var tiles = result.tiles
                    tiles[4] = side
                    save(tiles)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { result in
            if let replacing {
                Text("This photo looks \(result.tiles[4].colorName.lowercased()). Use it for the \(replacing.colorName.lowercased()) face?")
            } else {
                Text("The \(result.tiles[4].colorName.lowercased()) face is already saved.")
            }
        }
        .alert("Check your cube", isPresented: .init(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { if !queue.isEmpty { loadNext() } }
        } message: { Text(error ?? "") }
    }

    private var title: String {
        switch mode {
        case .review: return assembled == nil ? "Check cube" : "Your cube"
        case .edit: return manual ? "Enter cube" : "Edit face"
        case .adjust: return "Adjust grid"
        default: return "\(scan.saved.count) of 6 faces"
        }
    }

    private var toolbar: some View {
        HStack {
            RoundTool("xmark", "Close") { dismiss() }
            Spacer(minLength: 4)
            Text(title).font(.title3.bold()).lineLimit(1).minimumScaleFactor(0.8)
                .contentTransition(.numericText())
            Spacer(minLength: 4)
            if mode == .edit {
                RoundTool("rotate.right", "Rotate face clockwise") {
                    scan.rotate(face)
                    review = nil
                }
            } else {
                RoundTool("questionmark", "How to scan") { showHelp = true }
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 12)
    }

    @ViewBuilder private var prompt: some View {
        if mode == .review, let assembled {
            if assembled == .solved { Label("Already solved", systemImage: "checkmark.circle.fill") }
            else { orientation(.front) }
        } else if mode == .review, case let .choose(side, _, _) = review {
            orientation(side)
        } else if mode == .review {
            Text("Check the sticker colors")
        } else if mode == .edit, manual || !scan.saved.contains(face) {
            orientation(face)
        } else if mode == .edit {
            HStack { dot(face); Text("\(face.colorName) center") }
        } else if mode == .adjust {
            Text("Match the four corner stickers")
        } else if let side = replacing ?? (scan.remaining.count == 1 ? scan.remaining.first : nil) {
            HStack { dot(side); Text("Show the \(side.colorName.lowercased()) center") }
        } else if mode == .library {
            Text("One photo per face, in any order")
        } else if scan.saved.isEmpty {
            Text("Show any face")
        } else {
            Text("Turn the whole cube")
        }
    }

    private func dot(_ color: Face) -> some View {
        Circle().fill(color.color).frame(width: 14, height: 14)
            .overlay(Circle().strokeBorder(.black.opacity(0.1)))
    }

    private func orientation(_ side: Face) -> some View {
        HStack(spacing: 6) {
            dot(side)
            Text("\(side.colorName) front")
            dot(side.above).padding(.leading, 10)
            Text("\(side.above.colorName) up")
        }
    }

    private var faceStrip: some View {
        HStack(spacing: 0) {
            ForEach(FaceScan.order, id: \.self) { item in
                let saved = scan.saved.contains(item)
                if item != FaceScan.order.first { Spacer(minLength: 0) }
                Button { edit(item) } label: {
                    FaceChip(face: item, cube: mode == .review ? assembled ?? scan.cube : scan.cube,
                             current: focused == item, filled: saved || (face == item && mode == .edit))
                }
                .accessibilityLabel("\(item.colorName) face")
                .accessibilityValue(saved ? "Saved" : "Empty")
                .accessibilityHint("Edit stickers")
                .accessibilityAddTraits(focused == item ? .isSelected : [])
                .buttonStyle(Press())
            }
        }.disabled(mode == .adjust)
    }

    @ViewBuilder private var stage: some View {
        switch mode {
        case .edit: editor
        case .camera:
            ZStack {
                Color.black
                if cameraReady {
                    Viewfinder(camera: camera) { result in
                        Task { @MainActor in observe(result) }
                    }
                    if let reading {
                        FaceOverlay(grid: reading.grid, colors: reading.tiles)
                    }
                } else { ProgressView().tint(.white) }
            }.clipShape(.rect(cornerRadius: 24))
        case .library:
            Button { picking = true } label: {
                PhotoStack().contentShape(Rectangle())
            }.buttonStyle(Press()).accessibilityLabel("Choose photos")
        case .adjust:
            if let captured {
                ZStack {
                    Color.black
                    Image(uiImage: captured).resizable().scaledToFit()
                    FaceOverlay(grid: grid, colors: nil) { grid = $0 }
                }.clipShape(.rect(cornerRadius: 22))
            }
        case .review:
            if case let .choose(side, _, options) = review {
                OrientationPicker(options: options) { tiles in
                    withAnimation(layoutAnimation) { review = review?.choosing(tiles) }
                }.id(side)
            } else {
                OrbitCube(cube: assembled ?? scan.cube, pose: $pose)
                    .padding(.horizontal, 8)
            }
        }
    }

    private func edit(_ next: Face) {
        if let assembled { scan.cube = assembled }
        face = next
        replacing = nil
        captured = nil
        resetTracking()
        mode = .edit
        paint = face == .up ? .front : .up
        if let suggestion, face.indices.contains(suggestion.index) { paint = suggestion.color }
    }

    private var editor: some View {
        Grid(horizontalSpacing: 5, verticalSpacing: 5) {
            ForEach(0..<3, id: \.self) { row in
                GridRow {
                    ForEach(0..<3, id: \.self) { col in
                        let i = row * 3 + col
                        let tile = scan.cube.tiles[face.start + i]
                        Button { scan.cube.tiles[face.start + i] = paint; review = nil } label: {
                            RoundedRectangle(cornerRadius: 15, style: .continuous)
                                .fill(tile.color.gradient)
                                .overlay {
                                    if suggestion?.index == face.start + i {
                                        Circle().strokeBorder(.white, lineWidth: 4).shadow(radius: 2).padding(9)
                                    }
                                    if i == 4 {
                                        Image(systemName: "lock.fill")
                                            .foregroundStyle(Color.graphite.opacity(0.36))
                                            .font(.system(size: 19, weight: .semibold))
                                    }
                                }
                        }.buttonStyle(Press())
                        .accessibilityLabel("Row \(row+1), column \(col+1), \(tile.colorName)")
                        .accessibilityValue(suggestion?.index == face.start + i ? "Check this sticker" : "")
                        .disabled(i == 4)
                    }
                }
            }
        }
        .padding(7)
        .background(Color.graphite, in: .rect(cornerRadius: 22))
    }

    private var palette: some View {
        HStack(spacing: 0) {
            ForEach([Face.down,.up,.left,.right,.back,.front], id: \.self) { color in
                if color != .down { Spacer(minLength: 0) }
                Button { paint = color } label: {
                    Circle().fill(color.color)
                        .overlay(Circle().strokeBorder(.black.opacity(0.12)))
                        .overlay {
                            if paint == color {
                                Image(systemName: "checkmark").font(.headline.bold())
                                    .foregroundStyle(color == .down || color == .up ? Color.graphite : .white)
                            }
                        }
                        .frame(maxWidth: 37, maxHeight: 37)
                        .aspectRatio(1, contentMode: .fit)
                        .padding(4)
                        .overlay(Circle().strokeBorder(Color.ink, lineWidth: paint == color ? 2.5 : 0))
                }.buttonStyle(Press()).accessibilityLabel(color.colorName)
                    .accessibilityAddTraits(paint == color ? .isSelected : [])
            }
        }.frame(height: 46)
    }

    private var status: String {
        if let center {
            if !scan.accepts(center, replacing: replacing) {
                if let replacing { return "Find the \(replacing.colorName.lowercased()) center to replace this face." }
                return "\(center.colorName) saved"
            }
            return automatic ? "Hold steady" : "Tap the shutter"
        }
        if let lastSaved, replacing == nil { return "\(lastSaved.colorName) saved" }
        return automatic ? "Hold all nine stickers in view to scan." : "Keep all nine stickers in view, then tap the shutter."
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(.subheadline).foregroundStyle(Color.detail)
            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var controls: some View {
        switch mode {
        case .edit:
            palette
            if case let .issue(message, fix?) = review, face.indices.contains(fix.index) {
                hint(message)
            }
            if manual {
                hint("Pick a color, then tap the stickers.")
            } else {
                HStack(spacing: 18) {
                    Button { retake() } label: {
                        Label(scan.saved.contains(face) ? "Retake" : "Scan", systemImage: Self.cameraAvailable ? "camera" : "photo")
                    }
                    if let photo = photos[face] {
                        Button {
                            replacing = face
                            captured = photo.0
                            grid = photo.1
                            mode = .adjust
                        } label: { Label("Adjust", systemImage: "viewfinder") }
                    }
                    if !scan.saved.contains(face) {
                        Button("Cancel") { resumeScan() }
                    }
                }.font(.subheadline.weight(.medium)).frame(minHeight: 42)
            }
            let final = scan.remaining.allSatisfy { $0 == face }
            let action = manual ? (final ? "Solve cube" : "Next face") : (final ? "Check cube" : "Save face")
            if let suggestion, face.indices.contains(suggestion.index) {
                PrimaryButton("Change to \(suggestion.color.colorName.lowercased())", symbol: "checkmark") {
                    scan.cube.tiles[suggestion.index] = suggestion.color
                    review = nil
                    advance()
                }
            } else {
                PrimaryButton(action, symbol: manual && final ? "play.fill" : "arrow.right", action: advance)
            }
        case .library:
            if Self.cameraAvailable {
                Link("Allow camera access in Settings", destination: URL(string: UIApplication.openSettingsURLString)!)
                    .font(.subheadline)
            }
            PrimaryButton(replacing == nil && scan.remaining.count > 1 ? "Choose photos" : "Choose photo",
                          symbol: "photo.on.rectangle") { picking = true }
            if replacing != nil {
                Button("Cancel retake") { resumeScan() }.frame(minHeight: 44)
            } else {
                Button("Enter by hand") { edit(scan.remaining.first ?? .front) }.frame(minHeight: 44)
            }
        case .camera:
            HStack(spacing: 6) {
                if let saved = center ?? lastSaved, scan.saved.contains(saved), replacing == nil {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                }
                hint(status)
            }.frame(minHeight: 26).accessibilityElement(children: .combine)
            HStack {
                Button { picking = true } label: {
                    Image(systemName: "photo.on.rectangle").font(.system(size: 23)).frame(width: 48, height: 48)
                }.accessibilityLabel("Choose photos")
                Spacer()
                Button(action: shutter) {
                    Circle().fill(Color.accent).padding(6)
                        .overlay(Circle().strokeBorder(Color.link.opacity(0.3), lineWidth: 3))
                        .overlay(Circle().trim(from: 0, to: progress).stroke(Color.link, lineWidth: 4).rotationEffect(.degrees(-90)))
                        .frame(width: 68, height: 68)
                        .animation(reduce ? nil : .linear(duration: 0.11), value: progress)
                }.disabled(!cameraReady).accessibilityLabel("Capture face")
                Spacer()
                if replacing != nil {
                    Button("Cancel") { resumeScan() }.frame(minHeight: 48)
                } else {
                    Button { edit(center ?? scan.remaining.first ?? .front) } label: {
                        Image(systemName: "pencil").font(.system(size: 23)).frame(width: 48, height: 48)
                    }.accessibilityLabel("Enter by hand")
                }
            }.padding(.horizontal, 8)
        case .adjust:
            hint("Drag each dot to the middle of its sticker.")
            PrimaryButton("Read face", symbol: "viewfinder") {
                if let image = captured {
                    let result = PhotoGrid.reader(image).sample(grid)
                    if scan.accepts(result.tiles[4], replacing: replacing) { save(result.tiles) }
                    else { uncertain = result }
                }
            }
            Button(queue.isEmpty ? "Cancel" : "Skip photo") {
                if queue.isEmpty { resumeScan() }
                else { loadNext() }
            }.frame(minHeight: 44)
        case .review:
            if let assembled {
                hint("Tap a face to edit its stickers.")
                if assembled == .solved {
                    PrimaryButton("Done", symbol: "checkmark") { dismiss() }
                } else {
                    PrimaryButton("Solve cube", symbol: "play.fill") { solve(assembled) }
                }
            } else if case let .choose(side, _, _) = review {
                hint("Tap the grid that matches your \(side.colorName.lowercased()) face.")
                Button("Edit this face") { edit(side) }.frame(minHeight: 44)
            } else if case let .issue(message, _) = review {
                hint(message)
            }
        }
    }

    private func resetTracking() {
        reading = nil
        progress = 0
        hold = SteadyFace()
    }

    private func observe(_ result: FaceReading?) {
        guard needsCamera, !busy, error == nil else { return }
        reading = result
        guard automatic, let center, scan.accepts(center, replacing: replacing) else {
            hold = SteadyFace()
            progress = 0
            return
        }
        progress = hold.progress(result, expected: center, at: ProcessInfo.processInfo.systemUptime)
        if progress >= 1, let result { save(result.tiles) }
    }

    private func retake() {
        replacing = face
        lastSaved = nil
        captured = nil
        resetTracking()
        mode = activeMode
    }

    private func shutter() {
        if let reading, reading.reliable, scan.accepts(reading.tiles[4], replacing: replacing) {
            save(reading.tiles)
            return
        }
        busy = true
        camera.capture { data in
            Task { @MainActor in
                task = Task { await process(data) }
            }
        }
    }

    private func loadNext() {
        busy = true
        let item = queue.removeFirst()
        task = Task { await process(try? await item.loadTransferable(type: Data.self)) }
    }

    private func process(_ data: Data?) async {
        guard let data, let original = UIImage(data: data) else {
            busy = false
            if queue.isEmpty { resumeScan() }
            error = "Couldn’t read this photo. Choose a different one."
            return
        }
        let image = await original.byPreparingThumbnail(ofSize: CGSize(width: 1200, height: 1200)) ?? original
        let reader = PhotoGrid.reader(image)
        let found = await Task.detached(priority: .userInitiated) { reader.find() }.value
        guard !Task.isCancelled else { return }
        busy = false
        captured = image
        grid = found?.grid ?? .standard
        if let found, found.reliable, scan.accepts(found.tiles[4], replacing: replacing) {
            save(found.tiles)
        } else {
            mode = .adjust
        }
    }

    private func save(_ tiles: [Face]) {
        guard scan.record(tiles, replacing: replacing) else { return }
        let side = tiles[4]
        photos[side] = captured.map { ($0, grid) }
        lastSaved = side
        review = nil
        captureCount += 1
        resumeScan()
    }

    private func resumeScan() {
        captured = nil
        replacing = nil
        resetTracking()
        if !queue.isEmpty { loadNext() }
        else if let next = scan.remaining.first {
            face = next
            mode = activeMode
        } else { checkCube() }
    }

    private func advance() {
        scan.saveEdit(face)
        if manual {
            if let next = scan.remaining.first { edit(next) }
            else { solve(scan.cube) }
        } else { resumeScan() }
    }

    private func checkCube() {
        mode = .review
        if assembled != nil { return }
        let snapshot = scan
        busy = true
        task = Task {
            let result = await Task.detached(priority: .userInitiated) { snapshot.review() }.value
            guard !Task.isCancelled else { return }
            busy = false
            review = result
            pose = .guide
            if let suggestion, let side = Face(rawValue: suggestion.index / 9) { edit(side) }
        }
    }

    private func solve(_ cube: Cube) {
        busy = true
        task = Task {
            defer { busy = false }
            do {
                let plan = try await Task.detached(priority: .userInitiated) { try Walkthrough(cube: cube) }.value
                if !Task.isCancelled { open(plan) }
            } catch { self.error = error.localizedDescription }
        }
    }
}
