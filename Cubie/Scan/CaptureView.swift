import AVFoundation
import PhotosUI
import SwiftUI

private enum EntryMode { case camera, library, edit, photo, review }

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
    @State private var photos = [Face: (UIImage, FaceReading)]()
    @State private var photoReading: FaceReading?
    @State private var target: SamplePoint?
    @State private var targetTask: Task<Void, Never>?
    @State private var torch = false
    @State private var switchingLight = false
    @State private var lightUnavailable = false
    @State private var showTapHint = false
    @State private var picking = false
    @State private var selection = [PhotosPickerItem]()
    @State private var queue = [PhotosPickerItem]()
    @State private var busy = false
    @State private var error: String?
    @State private var uncertain: FaceReading?
    @State private var showHelp = false
    @State private var task: Task<Void,Never>?
    @State private var reading: FaceReading?
    @State private var liveFrame: FaceReading?
    @State private var hold = SteadyFace()
    @State private var progress = 0.0
    @State private var captureCount = 0
    @State private var showSaved = false
    @State private var lastSaved: Face?
    @State private var duplicate: Face?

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
        guard let reading, reading.reliable || (automatic && hold.progress > 0) else { return nil }
        return reading.tiles[4]
    }
    private var focused: Face? {
        switch mode {
        case .edit: face
        case .photo: photoReading?.tiles[4] ?? replacing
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
            guard needsCamera else {
                camera.stop()
                torch = false
                lightUnavailable = false
                cameraReady = false
                resetTracking()
                return
            }
            let ready = await camera.start()
            guard !Task.isCancelled else { return }
            cameraReady = ready
            if !ready { mode = .library }
        }
        .task(id: needsCamera && cameraReady && center == nil && !busy) {
            showTapHint = false
            guard needsCamera, cameraReady, center == nil, !busy else { return }
            try? await Task.sleep(for: .seconds(2.5))
            if !Task.isCancelled { showTapHint = true }
        }
        .task(id: captureCount) {
            showSaved = captureCount > 0 && mode == .camera
            guard showSaved else { return }
            try? await Task.sleep(for: .milliseconds(480))
            if !Task.isCancelled { showSaved = false }
        }
        .task(id: lightUnavailable) {
            guard lightUnavailable else { return }
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { lightUnavailable = false }
        }
        .onDisappear { camera.stop(); task?.cancel(); targetTask?.cancel() }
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
        case .photo: return "Check photo"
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
        } else if mode == .photo {
            if let side = photoReading?.tiles[4] {
                HStack {
                    dot(side)
                    Text(scan.saved.contains(side) && replacing != side ? "\(side.colorName) already saved" : "\(side.colorName) center")
                }
            } else {
                Text("Tap the center sticker")
            }
        } else if mode == .library, let duplicate {
            Text("\(duplicate.colorName) already scanned")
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
        }.disabled(mode == .photo)
    }

    @ViewBuilder private var stage: some View {
        switch mode {
        case .edit: editor
        case .camera:
            ZStack(alignment: .topTrailing) {
                Color.black
                if cameraReady {
                    GeometryReader { geo in
                        Viewfinder(camera: camera) { result, time in
                            Task { @MainActor in observe(result, at: time) }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { location in
                            guideCamera(at: SamplePoint(location.x,location.y) / geo.size.width)
                        }
                    }
                    if let overlay = hold.overlay {
                        FaceOverlay(reading: overlay, saved: scan.saved.contains(overlay.tiles[4]) && replacing == nil)
                            .animation(reduce ? nil : .linear(duration: 0.085), value: overlay.grid)
                            .id(hold.trackID)
                    } else if let target {
                        ScanTarget(point: target)
                    }
                    if PhotoCamera.hasTorch { lightButton.padding(12) }
                } else { ProgressView().tint(.white).frame(maxWidth: .infinity, maxHeight: .infinity) }
            }.clipShape(.rect(cornerRadius: 24))
        case .library:
            Button { picking = true } label: {
                PhotoStack().contentShape(Rectangle())
            }.buttonStyle(Press()).accessibilityLabel("Choose photos")
        case .photo:
            if let captured {
                GeometryReader { geo in
                    ZStack {
                        Color.black
                        Image(uiImage: captured).resizable().scaledToFit()
                        if let photoReading { FaceOverlay(reading: photoReading) }
                        else if let target { ScanTarget(point: target) }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { location in
                        locateFace(in: captured, at: SamplePoint(location.x,location.y) / geo.size.width)
                    }
                    .accessibilityLabel("Photo of cube")
                    .accessibilityHint("Tap the center sticker to locate the face.")
                    .clipShape(.rect(cornerRadius: 22))
                }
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
        if lightUnavailable { return "The camera light is unavailable." }
        if let center {
            if !scan.accepts(center, replacing: replacing) {
                if let replacing { return "Find the \(replacing.colorName.lowercased()) center to replace this face." }
                return "\(center.colorName) saved"
            }
            if automatic && hold.needsHelp {
                return torch ? "Tilt slightly to reduce glare." : "Tap the shutter to take a photo."
            }
            return automatic ? "Hold steady" : "Tap the shutter"
        }
        if target != nil { return "Hold steady" }
        if showTapHint { return "Try tapping the center sticker." }
        if let lastSaved, replacing == nil { return "\(lastSaved.colorName) saved" }
        return automatic ? "Hold all nine stickers in view to scan." : "Keep all nine stickers in view, then tap the shutter."
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(.subheadline).foregroundStyle(Color.detail)
            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var editActions: some View {
        Button { retake() } label: {
            HStack(spacing: 6) {
                Image(systemName: Self.cameraAvailable ? "camera" : "photo")
                Text(scan.saved.contains(face) ? "Retake" : "Scan")
            }
        }
        if let photo = photos[face] {
            Button {
                replacing = face
                captured = photo.0
                photoReading = photo.1
                mode = .photo
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "photo")
                    Text("View photo")
                }
            }
        }
        if !scan.saved.contains(face) {
            Button("Cancel") { resumeScan() }
        }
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
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 26) { editActions }.fixedSize(horizontal: true, vertical: false)
                    VStack(spacing: 4) { editActions }
                }
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
                .buttonStyle(EditActionStyle())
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
                if !lightUnavailable && !showTapHint && target == nil, let saved = center ?? lastSaved, scan.saved.contains(saved), replacing == nil {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                }
                hint(status)
            }.frame(minHeight: 26).accessibilityElement(children: .combine)
            HStack {
                Button { picking = true } label: {
                    Image(systemName: "photo.on.rectangle").font(.system(size: 23)).frame(width: 48, height: 48)
                }.accessibilityLabel("Choose photos")
                Spacer()
                let success = showSaved && progress == 0 && target == nil
                Button(action: shutter) {
                    Circle().fill(success ? Color.green : Color.accent).padding(6)
                        .overlay(Circle().strokeBorder(Color.link.opacity(0.3), lineWidth: 3))
                        .overlay(Circle().trim(from: 0, to: success ? 1 : progress)
                            .stroke(success ? Color.green : Color.link, lineWidth: 4)
                            .rotationEffect(.degrees(-90)))
                        .overlay {
                            if success {
                                Image(systemName: "checkmark").font(.title2.bold()).foregroundStyle(.white)
                            }
                        }
                        .frame(width: 68, height: 68)
                        .animation(reduce || progress == 0 ? nil : .linear(duration: 0.09), value: progress)
                }.disabled(!cameraReady || switchingLight).accessibilityLabel("Capture face")
                Spacer()
                if replacing != nil {
                    Button("Cancel") { resumeScan() }.frame(minHeight: 48)
                } else {
                    Button { edit(center ?? scan.remaining.first ?? .front) } label: {
                        Image(systemName: "pencil").font(.system(size: 23)).frame(width: 48, height: 48)
                    }.accessibilityLabel("Enter by hand")
                }
            }.padding(.horizontal, 8)
        case .photo:
            if let result = photoReading {
                let valid = scan.accepts(result.tiles[4], replacing: replacing)
                if valid {
                    hint("If the dots are off, tap the center sticker.")
                } else {
                    hint("Choose the center color if it was misread.")
                }
                PrimaryButton(valid ? "Use this face" : "Choose center", symbol: valid ? "checkmark" : "eyedropper") {
                    if valid { save(result.tiles) }
                    else { uncertain = result }
                }
            } else {
                if target != nil {
                    hint("Couldn’t see all nine stickers. Try another photo.")
                }
                if queue.isEmpty {
                    PrimaryButton(Self.cameraAvailable ? "Retake" : "Choose another photo",
                                  symbol: Self.cameraAvailable ? "camera" : "photo") {
                        captured = nil
                        resetTracking()
                        mode = activeMode
                        if activeMode == .library { picking = true }
                    }
                }
            }
            Button(queue.isEmpty ? "Cancel" : "Skip photo") {
                if let replacing, queue.isEmpty, scan.saved.contains(replacing) {
                    photoReading = nil
                    edit(replacing)
                } else { resumeScan() }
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

    private var lightButton: some View {
        Button {
            switchingLight = true
            resetTracking()
            let enabled = !torch
            Task {
                let changed = await camera.setTorch(enabled)
                switchingLight = false
                guard needsCamera else { return }
                lightUnavailable = !changed
                if changed { torch = enabled }
            }
        } label: {
            Image(systemName: torch ? "bolt.fill" : "bolt.slash.fill")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(torch ? Color.black : .white)
                .frame(width: 46, height: 46)
                .background(torch ? Color.yellow : Color.black.opacity(0.56), in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.3), lineWidth: 1))
                .contentTransition(reduce ? .identity : .symbolEffect(.replace))
        }
        .buttonStyle(Press())
        .disabled(switchingLight)
        .accessibilityLabel("Camera light")
        .accessibilityValue(torch ? "On" : "Off")
        .accessibilityHint(torch ? "Turn off the light" : "Turn on the light")
        .sensoryFeedback(.selection, trigger: torch)
    }

    private func guideCamera(at point: SamplePoint) {
        resetTracking()
        target = point
        camera.targetCenter(point)
        targetTask = Task {
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { target = nil }
        }
    }

    private func resetTracking() {
        if target != nil { camera.targetCenter(nil) }
        targetTask?.cancel()
        target = nil
        reading = nil
        liveFrame = nil
        progress = 0
        hold = SteadyFace()
    }

    private func observe(_ result: FaceReading?, at time: Double) {
        guard needsCamera, !busy, !switchingLight, error == nil else { return }
        liveFrame = result
        let agreed = hold.observe(result, at: time)
        guard automatic else { reading = result; return }
        reading = hold.preview
        guard let center, scan.accepts(center, replacing: replacing) else {
            progress = 0
            return
        }
        progress = hold.progress
        if let agreed { save(agreed) }
    }

    private func retake() {
        replacing = face
        lastSaved = nil
        captured = nil
        resetTracking()
        mode = activeMode
    }

    private func shutter() {
        // A preview can persist through a missed frame. The shutter must
        // always use a fresh reading or request a full-resolution photo.
        if let reading = liveFrame, reading.reliable {
            if scan.accepts(reading.tiles[4], replacing: replacing) { save(reading.tiles) }
            else { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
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
        duplicate = nil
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
        guard !Task.isCancelled else { return }
        locateFace(in: image)
    }

    private func locateFace(in image: UIImage, at point: SamplePoint? = nil) {
        busy = true
        let reader = PhotoGrid.reader(image)
        task = Task {
            let found = await Task.detached(priority: .userInitiated) { reader.find(near: point) }.value
            guard !Task.isCancelled else { return }
            busy = false
            captured = image
            photoReading = found
            if let found, found.reliable, replacing == nil, scan.isDuplicate(found.tiles) {
                duplicate = found.tiles[4]
                lastSaved = found.tiles[4]
                resumeScan()
            } else if let found, found.reliable, scan.accepts(found.tiles[4], replacing: replacing),
                      point == nil || replacing == nil {
                save(found.tiles)
            } else {
                mode = .photo
                target = point
            }
        }
    }

    private func save(_ tiles: [Face]) {
        guard scan.record(tiles, replacing: replacing) else { return }
        let side = tiles[4]
        if let captured, let photoReading { photos[side] = (captured, photoReading) }
        else { photos[side] = nil }
        lastSaved = side
        duplicate = nil
        review = nil
        captureCount += 1
        resumeScan(keepOverlay: mode == .camera && captured == nil)
    }

    private func resumeScan(keepOverlay: Bool = false) {
        captured = nil
        photoReading = nil
        replacing = nil
        if keepOverlay {
            // Keep the green check on the same grid while the user turns
            // the cube. Saved centers can't trigger another capture.
            progress = 0
            targetTask?.cancel()
            target = nil
            camera.targetCenter(nil)
        } else {
            resetTracking()
        }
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

private struct EditActionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fixedSize(horizontal: true, vertical: false)
            .frame(minHeight: 44)
            .foregroundStyle(Color.link)
            .opacity(configuration.isPressed ? 0.5 : 1)
            .contentShape(Rectangle())
    }
}
