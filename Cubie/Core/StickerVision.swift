import Foundation
import Vision

extension FaceFinder {
    /// Apple Vision looks for individual stickers. The face itself often
    /// has no continuous border, especially on white or stickerless cubes.
    func visionPatches() -> [Patch] {
        guard let provider = CGDataProvider(data: Data(rgba) as CFData),
              let image = CGImage(width: size, height: size, bitsPerComponent: 8,
                                  bitsPerPixel: 32, bytesPerRow: size*4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: false,
                                  intent: .defaultIntent) else { return [] }
        let request = VNDetectRectanglesRequest()
        request.minimumSize = 0.045
        request.minimumAspectRatio = 0.62
        request.quadratureTolerance = 24
        request.minimumConfidence = 0.4
        request.maximumObservations = 30
        do {
            try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        } catch {
            // Color and seam detection are independent of Vision availability.
            return []
        }
        let n = Double(size)
        return (request.results ?? []).compactMap { rect in
            let points = [rect.topLeft, rect.topRight, rect.bottomRight, rect.bottomLeft]
                .map { SamplePoint($0.x, 1-$0.y) * n }
            let lengths = (0..<4).map { i in
                let edge = points[(i+1)%4] - points[i]
                return hypot(edge.x,edge.y)
            }
            let side = lengths.reduce(0,+)/4
            guard side < n*0.36, lengths.min()! > lengths.max()!*0.55 else { return nil }
            return Patch(center: points.reduce(.zero,+)/4, side: side)
        }
    }
}
