import AVFoundation
import PhotosUI
import SwiftUI

private enum EntryMode { case camera, library, edit, adjust }

struct CaptureView: View {
    let manual: Bool
    let open: (Walkthrough) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.scenePhase) private var scenePhase
    @State private var cube = Cube.solved
    @State private var face = Face.front
    @State private var confirmed = Set<Face>()
    @State private var paint = Face.up
    @State private var camera = PhotoCamera()
    @State private var mode: EntryMode
    @State private var cameraReady = false
    @State private var captured: UIImage?
    @State private var picking = false
    @State private var selection: PhotosPickerItem?
    @State private var busy = false
    @State private var error: String?
    @State private var uncertain: FaceReading?
    @State private var showHelp = false
    @State private var task: Task<Void,Never>?
    @State private var reading: FaceReading?
    @State private var grid = FaceGrid.standard
    @State private var hold = SteadyFace()
    @State private var progress = 0.0
    @State private var automatic = true
    @State private var captureCount = 0

    init(manual: Bool, open: @escaping (Walkthrough) -> Void) {
        self.manual = manual
        self.open = open
        _mode = State(initialValue: manual ? .edit : .camera)
    }

    private let faces = Face.sides + [.up, .down]
    private var canSolve: Bool { faces.allSatisfy { $0 == face || confirmed.contains($0) } }
    private static let cameraAvailable = AVCaptureDevice.default(for: .video) != nil
    private var activeMode: EntryMode { manual ? .edit : Self.cameraAvailable ? .camera : .library }
    private var layoutAnimation: Animation? { reduce ? nil : .snappy(duration: 0.28) }
    private var needsCamera: Bool { mode == .camera && !showHelp && !picking && scenePhase == .active && selection == nil }

    var body: some View {
        Workspace { split in
            VStack(spacing: 0) {
                toolbar
                HStack(spacing: 6) {
                    Circle().fill(face.color).frame(width: 14, height: 14).overlay(Circle().strokeBorder(.black.opacity(0.1)))
                    Text("\(face.colorName) center").fontWeight(.semibold)
                    Image(systemName: "arrow.up").font(.system(size: 14, weight: .bold)).padding(.leading, 5)
                    Text("\(face.above.colorName) above")
                }
                .font(.system(size: 16))
                .lineLimit(1).minimumScaleFactor(0.8)
                .padding(.horizontal, 6)
                .padding(.vertical, split ? 18 : 12)
                GeometryReader { area in
                    let side = max(0, min(area.size.width, area.size.height, 510))
                    stage
                        .frame(width: side, height: side)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .transition(.opacity)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 18)
            }
        } controls: { split, compact in
            VStack(spacing: compact ? 10 : 17) {
                HStack(spacing: 0) {
                    ForEach(faces, id: \.self) { item in
                        if item != faces.first { Spacer(minLength: 0) }
                        Button { select(item) } label: {
                            FaceChip(face: item, cube: cube, current: face == item,
                                     filled: confirmed.contains(item) || (face == item && mode == .edit))
                        }
                        .accessibilityLabel("\(item.colorName) face")
                        .accessibilityAddTraits(face == item ? .isSelected : [])
                        .buttonStyle(Press())
                    }
                }.disabled(mode == .adjust)
                if split { Divider().padding(.vertical, 3) }
                controls
            }
            .padding(.horizontal, split || compact ? 12 : 20)
            .padding(.vertical, compact ? 13 : 22)
            .frame(maxWidth: 440)
        }
        .background(.white)
        .disabled(busy)
        .animation(layoutAnimation, value: mode)
        .sensoryFeedback(.selection, trigger: face)
        .sensoryFeedback(.success, trigger: captureCount)
        .overlay { if busy { ProgressView().padding(20).background(.regularMaterial, in: Circle()) } }
        .sheet(isPresented: $showHelp) { HelpView() }
        .task(id: needsCamera) {
            guard needsCamera else { camera.stop(); cameraReady = false; return }
            let ready = await camera.start()
            guard !Task.isCancelled else { return }
            cameraReady = ready
            if !ready { mode = .library }
        }
        .onDisappear { camera.stop(); task?.cancel() }
        .photosPicker(isPresented: $picking, selection: $selection, matching: .images)
        .onChange(of: selection) { _, item in
            guard let item else { return }
            busy = true
            task = Task {
                defer { busy = false; selection = nil }
                guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data)
                else { error = "Choose a different photo."; return }
                await process(image)
            }
        }
        .confirmationDialog("The center looks different. Use the \(face.colorName.lowercased()) center anyway?",
                            isPresented: .init(get: { uncertain != nil }, set: { if !$0 { uncertain = nil } }),
                            titleVisibility: .visible, presenting: uncertain) { result in
            Button("Use \(face.colorName.lowercased()) center") { accept(result, trustCenter: true) }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Check your cube", isPresented: .init(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") {}
        } message: { Text(error ?? "") }
    }

    private var toolbar: some View {
        HStack {
            RoundTool("xmark", "Close") { dismiss() }
            Spacer(minLength: 4)
            Text(manual ? "Enter cube" : "Scan cube").font(.title3.bold()).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            if mode == .edit {
                RoundTool("rotate.right", "Rotate face clockwise") {
                    let old = cube.tiles
                    for i in 0..<9 { cube.tiles[face.start + i] = old[face.start + (2-i%3)*3 + i/3] }
                }
            } else {
                RoundTool("questionmark", "How to scan") { showHelp = true }
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 12)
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
            photoPicker {
                VStack(spacing: 14) {
                    Image(systemName: "photo.badge.plus").font(.system(size: 42, weight: .medium))
                    Text("Choose a photo").font(.headline)
                }
                .foregroundStyle(Color.accent)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.white.opacity(0.85), in: .rect(cornerRadius: 25))
            }
        case .adjust:
            if let captured {
                ZStack {
                    Color.black
                    Image(uiImage: captured).resizable().scaledToFit()
                    FaceOverlay(grid: grid, colors: nil) { grid = $0 }
                }
                .clipShape(.rect(cornerRadius: 22))
            }
        }
    }

    private func select(_ next: Face) {
        face = next
        captured = nil
        resetTracking()
        mode = confirmed.contains(next) ? .edit : activeMode
        paint = face == .up ? .front : .up
    }

    private var editor: some View {
        Grid(horizontalSpacing: 5, verticalSpacing: 5) {
            ForEach(0..<3, id: \.self) { row in
                GridRow {
                    ForEach(0..<3, id: \.self) { col in
                        let i = row * 3 + col
                        let tile = cube.tiles[face.start + i]
                        Button { cube.tiles[face.start + i] = paint } label: {
                            RoundedRectangle(cornerRadius: 15, style: .continuous)
                                .fill(tile.color.gradient)
                                .overlay {
                                    if i == 4 {
                                        Image(systemName: "lock.fill")
                                            .foregroundStyle(Color.ink.opacity(0.36))
                                            .font(.system(size: 19, weight: .semibold))
                                    }
                                }
                        }.buttonStyle(Press())
                        .accessibilityLabel("Row \(row+1), column \(col+1), \(tile.colorName)")
                        .disabled(i == 4)
                    }
                }
            }
        }
        .padding(7)
        .background(Color.ink, in: .rect(cornerRadius: 22))
    }

    private var status: String {
        if let reading, reading.reliable {
            if reading.tiles[4] != face { return "Show the \(face.colorName.lowercased()) center." }
            return automatic ? "Hold steady" : "Face found"
        }
        return automatic ? "Keep one whole face in view for automatic capture." : "Show a face, then tap the shutter."
    }

    @ViewBuilder private var controls: some View {
        switch mode {
        case .edit:
            HStack(spacing: 0) {
                ForEach([Face.down,.up,.left,.right,.back,.front], id: \.self) { color in
                    if color != .down { Spacer(minLength: 0) }
                    Button { paint = color } label: {
                        Circle().fill(color.color)
                            .overlay(Circle().strokeBorder(.black.opacity(0.12)))
                            .overlay {
                                if paint == color {
                                    Image(systemName: "checkmark").font(.headline.bold())
                                        .foregroundStyle(color == .down || color == .up ? Color.ink : .white)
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
            if manual {
                Text("Pick a color, then tap the stickers.")
                    .font(.subheadline).foregroundStyle(Color.detail)
            } else {
                HStack(spacing: 22) {
                    Button { retake() } label: {
                        Label("Retake", systemImage: Self.cameraAvailable ? "camera" : "photo")
                    }
                    if captured != nil {
                        Button { mode = .adjust } label: { Label("Adjust", systemImage: "viewfinder") }
                    }
                }.font(.subheadline.weight(.medium)).frame(minHeight: 42)
            }
            PrimaryButton(canSolve ? "Solve cube" : "Next face", symbol: canSolve ? "play.fill" : "arrow.right", action: advance)
        case .library:
            Text(Self.cameraAvailable ? "Allow camera access in Settings to take photos." : "Choose one photo for each face.")
                .font(.subheadline).foregroundStyle(Color.detail).multilineTextAlignment(.center)
            Button("Enter this face manually") { mode = .edit }.frame(minHeight: 52)
        case .camera:
            Text(status).font(.subheadline).foregroundStyle(Color.detail)
                .multilineTextAlignment(.center).frame(minHeight: 40)
            HStack {
                photoPicker {
                    Image(systemName: "photo.on.rectangle").font(.system(size: 23)).frame(width: 48, height: 48)
                }.accessibilityLabel("Choose photo")
                Spacer()
                Button(action: shutter) {
                    Circle().fill(Color.accent).padding(6)
                        .overlay(Circle().strokeBorder(Color.accent.opacity(0.3), lineWidth: 3))
                        .overlay(Circle().trim(from: 0, to: progress).stroke(Color.accent, lineWidth: 4).rotationEffect(.degrees(-90)))
                        .frame(width: 68, height: 68)
                        .animation(reduce ? nil : .linear(duration: 0.11), value: progress)
                }.disabled(!cameraReady).accessibilityLabel("Capture face")
                Spacer()
                Button { mode = .edit } label: {
                    Image(systemName: "pencil").font(.system(size: 23)).frame(width: 48, height: 48)
                }.accessibilityLabel("Enter by hand")
            }.padding(.horizontal, 8)
            Toggle("Auto capture", isOn: $automatic)
                .font(.subheadline.weight(.medium)).tint(Color.accent)
                .padding(.horizontal, 12)
                .onChange(of: automatic) { resetTracking() }
        case .adjust:
            Text("Drag the four dots to the centers of the corner stickers.")
                .font(.subheadline).foregroundStyle(Color.detail).multilineTextAlignment(.center)
            Button("Retake", action: retake).frame(minHeight: 44)
            PrimaryButton("Read face", symbol: "viewfinder") {
                if let image = captured {
                    accept(PhotoGrid.reader(image).sample(grid))
                }
            }
        }
    }

    private func photoPicker<Label: View>(@ViewBuilder label: @escaping @Sendable () -> Label) -> some View {
        Button { picking = true } label: { label() }
    }

    private func resetTracking() {
        reading = nil
        progress = 0
        hold = SteadyFace()
    }

    private func observe(_ result: FaceReading?) {
        guard needsCamera, !busy, error == nil else { return }
        reading = result
        guard automatic else { return }
        progress = hold.progress(result, expected: face, at: ProcessInfo.processInfo.systemUptime)
        if progress >= 1, let result { accept(result) }
    }

    private func retake() {
        captured = nil
        resetTracking()
        mode = activeMode
    }

    private func shutter() {
        if let reading, reading.reliable, reading.tiles[4] == face { accept(reading); return }
        busy = true
        camera.capture { data in
            Task { @MainActor in
                defer { busy = false }
                guard let data, let image = UIImage(data: data) else { error = "Try taking the photo again."; return }
                await process(image)
            }
        }
    }

    private func process(_ image: UIImage) async {
        let reader = PhotoGrid.reader(image)
        let found = await Task.detached(priority: .userInitiated) { reader.find() }.value
        guard !Task.isCancelled else { return }
        captured = image
        grid = found?.grid ?? .standard
        if let found, found.reliable, found.tiles[4] == face {
            accept(found)
        } else {
            mode = .adjust
        }
    }

    private func accept(_ result: FaceReading, trustCenter: Bool = false) {
        guard trustCenter || result.tiles[4] == face else {
            uncertain = result
            return
        }
        cube.tiles.replaceSubrange(face.indices, with: result.tiles)
        cube.tiles[face.start + 4] = face
        captureCount += 1
        resetTracking()
        mode = .edit
    }

    private func advance() {
        confirmed.insert(face)
        if let next = faces.first(where: { !confirmed.contains($0) }) {
            select(next)
        } else {
            let input = cube
            busy = true
            task = Task {
                defer { busy = false }
                do {
                    let plan = try await Task.detached(priority: .userInitiated) { try Walkthrough(cube: input) }.value
                    if !Task.isCancelled { open(plan) }
                } catch { self.error = error.localizedDescription }
            }
        }
    }
}

private struct FaceChip: View {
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
        .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(current ? Color.accent : .clear, lineWidth: 2))
        .contentShape(Rectangle())
    }
}
