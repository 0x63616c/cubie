@preconcurrency import AVFoundation
import SwiftUI

/// All session mutation and video analysis run on the same serial queue.
/// The preview owns the rotation coordinator so the sample buffer and the
/// visible image use the same orientation after folding or rotating.
final class PhotoCamera: NSObject, AVCapturePhotoCaptureDelegate, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "com.webb.Cubie.camera", qos: .userInitiated)
    private let output = AVCapturePhotoOutput()
    private let frames = AVCaptureVideoDataOutput()
    private var receive: (@Sendable (Data?) -> Void)?
    private var report: (@Sendable (FaceReading?, Double) -> Void)?
    private var lastFrame = -Double.infinity
    private var angle: CGFloat = 90
    private var target: SamplePoint?
    private var targetDeadline = 0.0
    private var previousBias: Float?

    static var hasTorch: Bool {
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)?.hasTorch == true
    }

    func setTorch(_ enabled: Bool) async -> Bool {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                continuation.resume(returning: configureTorch(enabled))
            }
        }
    }

    // The torch lights the live preview too. Keep the level low to limit
    // reflections on glossy stickers, and always release it with the camera.
    private func configureTorch(_ enabled: Bool) -> Bool {
        guard let device = (session.inputs.first as? AVCaptureDeviceInput)?.device,
              device.hasTorch, !enabled || (session.isRunning && device.isTorchAvailable) else { return false }
        if !enabled && device.torchMode == .off && previousBias == nil { return true }
        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            if enabled {
                try device.setTorchModeOn(level: 0.12)
                if previousBias == nil { previousBias = device.exposureTargetBias }
                // Preserve highlight detail on glossy yellow and white caps.
                let bias = max(device.minExposureTargetBias, min(-0.5, device.exposureTargetBias))
                device.setExposureTargetBias(bias, completionHandler: nil)
            } else {
                device.torchMode = .off
                if let previousBias {
                    device.setExposureTargetBias(previousBias, completionHandler: nil)
                    self.previousBias = nil
                }
            }
            return true
        } catch { return false }
    }

    func targetCenter(_ point: SamplePoint?) {
        queue.async { [self] in
            target = point
            targetDeadline = ProcessInfo.processInfo.systemUptime + 2
        }
    }

    func start() async -> Bool {
        guard AVCaptureDevice.default(for: .video) != nil else { return false }
        let allowed = await AVCaptureDevice.requestAccess(for: .video)
        guard allowed, !Task.isCancelled else { return false }
        return await withCheckedContinuation { continuation in
            queue.async { [self] in
                if session.inputs.isEmpty {
                    guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                          let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input)
                    else { continuation.resume(returning: false); return }
                    session.beginConfiguration()
                    session.sessionPreset = .photo
                    session.addInput(input)
                    guard session.canAddOutput(output) else {
                        session.removeInput(input)
                        session.commitConfiguration()
                        continuation.resume(returning: false)
                        return
                    }
                    session.addOutput(output)
                    if session.canAddOutput(frames) {
                        frames.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
                        frames.alwaysDiscardsLateVideoFrames = true
                        session.addOutput(frames)
                        frames.setSampleBufferDelegate(self, queue: queue)
                    }
                    session.commitConfiguration()
                }
                if !session.isRunning { session.startRunning() }
                continuation.resume(returning: session.isRunning)
            }
        }
    }

    func align(to rotation: CGFloat, onFrame: @escaping @Sendable (FaceReading?, Double) -> Void) {
        queue.async { [self] in
            if rotation != angle { target = nil }
            angle = rotation
            if let connection = frames.connection(with: .video), connection.isVideoRotationAngleSupported(rotation) {
                connection.videoRotationAngle = rotation
                report = onFrame
            }
        }
    }

    func stop() {
        queue.async { [self] in
            report = nil
            target = nil
            _ = configureTorch(false)
            lastFrame = -Double.infinity
            if session.isRunning { session.stopRunning() }
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        guard let report, time - lastFrame >= 0.095,
              let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastFrame = time
        let size = 216
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        let side = min(width,height)
        var pixels = [UInt8](repeating: 255, count: size*size*4)
        guard CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { return }
        if let base = CVPixelBufferGetBaseAddress(buffer)?.assumingMemoryBound(to: UInt8.self) {
            // Average four pixels per sample. Single-pixel downsampling
            // makes narrow seams and specular highlights flicker as hands move.
            let offsets = (0..<size).map { i in
                ((4*i+1)*side/(4*size), (4*i+3)*side/(4*size))
            }
            let origin = (height-side)/2*stride + (width-side)/2*4
            for y in 0..<size {
                let top = origin + offsets[y].0*stride
                let bottom = origin + offsets[y].1*stride
                for x in 0..<size {
                    let left = offsets[x].0*4, right = offsets[x].1*4
                    for channel in 0..<3 {
                        let a = left+channel, b = right+channel
                        let sum = Int(base[top+a]) + Int(base[top+b]) + Int(base[bottom+a]) + Int(base[bottom+b])
                        pixels[4*(y*size+x)+2-channel] = UInt8((sum+2)/4)
                    }
                }
            }
        }
        CVPixelBufferUnlockBaseAddress(buffer, .readOnly)
        if ProcessInfo.processInfo.systemUptime > targetDeadline { target = nil }
        report(FaceFinder(rgba: pixels, size: size).find(near: target), time)
    }

    func capture(_ handler: @escaping @Sendable (Data?) -> Void) {
        queue.async { [self] in
            guard session.isRunning, receive == nil else { handler(nil); return }
            receive = handler
            if let connection = output.connection(with: .video), connection.isVideoRotationAngleSupported(angle) {
                connection.videoRotationAngle = angle
            }
            output.capturePhoto(with: AVCapturePhotoSettings(), delegate: self)
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let data = error == nil ? photo.fileDataRepresentation() : nil
        queue.async { [self] in receive?(data); receive = nil }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings, error: Error?) {
        if error != nil { queue.async { [self] in receive?(nil); receive = nil } }
    }
}

struct Viewfinder: UIViewRepresentable {
    let camera: PhotoCamera
    let onFrame: @Sendable (FaceReading?, Double) -> Void

    final class Preview: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var rotation: AVCaptureDevice.RotationCoordinator?
        var observation: NSKeyValueObservation?
    }

    func makeUIView(context: Context) -> Preview {
        let view = Preview()
        let layer = view.layer as! AVCaptureVideoPreviewLayer
        layer.session = camera.session
        layer.videoGravity = .resizeAspectFill
        if let input = camera.session.inputs.first as? AVCaptureDeviceInput {
            let coordinator = AVCaptureDevice.RotationCoordinator(device: input.device, previewLayer: layer)
            view.rotation = coordinator
            view.observation = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) {
                [weak view, camera, onFrame] source, _ in
                let angle = source.videoRotationAngleForHorizonLevelPreview
                Task { @MainActor in
                    guard let layer = view?.layer as? AVCaptureVideoPreviewLayer,
                          let connection = layer.connection, connection.isVideoRotationAngleSupported(angle) else { return }
                    connection.videoRotationAngle = angle
                    camera.align(to: angle, onFrame: onFrame)
                }
            }
        }
        return view
    }
    func updateUIView(_ uiView: Preview, context: Context) {}
}

enum PhotoGrid {
    // Match the aspect-fit photo exactly, including EXIF and the letterbox.
    // This keeps taps in the same normalized space as live detections.
    static func reader(_ image: UIImage) -> FaceFinder {
        let n = 300, side = CGFloat(n)
        let scale = side / max(image.size.width, image.size.height)
        let sz = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let cropped = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { context in
            UIColor.black.setFill()
            context.fill(CGRect(x: 0, y: 0, width: side, height: side))
            image.draw(in: CGRect(x: (side - sz.width)/2, y: (side - sz.height)/2, width: sz.width, height: sz.height))
        }
        var pixels = [UInt8](repeating: 0, count: n*n*4)
        pixels.withUnsafeMutableBytes { bytes in
            let ctx = CGContext(data: bytes.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 4*n,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)!
            ctx.draw(cropped.cgImage!, in: CGRect(x: 0, y: 0, width: n, height: n))
        }
        return FaceFinder(rgba: pixels, size: n)
    }
}
