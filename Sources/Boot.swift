import AppKit
import UniformTypeIdentifiers
import AVFoundation
import ImageIO
import QuartzCore

private let introDuration = 14.80
private let fadeStart = 13.55
private let fireworksTime = 9.82
private let subtitles = [
    (start: 4.09, end: 7.19, line: "Under the starlight… the blade awakens."),
    (start: 8.14, end: 9.44, line: "I’m ChatGPT."),
    (start: 11.56, end: 12.77, line: "Ask me anything.")
]
private let supportedApps: Set<String> = ["com.openai.codex", "com.openai.chat", "com.openai.chatgpt"]
private let starlightColor = NSColor(red: 0.88, green: 0.81, blue: 1, alpha: 1)
private let midnight = NSColor(red: 0.016, green: 0.019, blue: 0.032, alpha: 1)

private func ease(_ value: Double, _ start: Double, _ end: Double) -> Double {
    let x = max(0, min(1, (value - start) / (end - start)))
    return x * x * (3 - 2 * x)
}

final class Artwork {
    let image: CGImage
    let plate: CGImage
    let lines: CGImage
    let fireworks: FireworkPlate
    let bladeX = 0.639
    let hiltY = 0.815
    let stars = [
        CGPoint(x: 0.088, y: 0.343), CGPoint(x: 0.135, y: 0.259),
        CGPoint(x: 0.207, y: 0.290), CGPoint(x: 0.246, y: 0.186),
        CGPoint(x: 0.312, y: 0.224), CGPoint(x: 0.370, y: 0.149),
        CGPoint(x: 0.419, y: 0.191)
    ]
    private let pixels: Data
    private let platePixels: Data
    private let openEyePixels: Data
    private let eyePatches: [EyePatch]
    private(set) lazy var skyMask = makeSkyMask()
    private lazy var fullyOpenEyes = eyePatches.compactMap { patch in
        patch.render(closed: pixels, open: openEyePixels, imageWidth: image.width, openness: 1)
            .map { (patch.region, $0) }
    }
    private let hairLayers: [HairLayer]
    private var previousBeat = Int.min
    private var previousFrame: [(CGRect, CGImage)] = []
    fileprivate static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    fileprivate static let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)

    init?(bundle: Bundle) {
        guard let original = Self.load("StarlightClosed", from: bundle),
              let openEyes = Self.load("StarlightOpen", from: bundle),
              let lines = Self.load("LineArt", from: bundle),
              let closed = Self.rasterize(original),
              let open = Self.rasterize(openEyes),
              openEyes.width == original.width, openEyes.height == original.height else { return nil }
        self.image = closed.image
        self.lines = lines
        fireworks = FireworkPlate(bundle: bundle)
        pixels = closed.pixels
        openEyePixels = open.pixels
        eyePatches = [
            EyePatch(image: original, landmarks: [
                (874, 273, 273, 300), (889, 274, 279, 301),
                (905, 275, 288, 303), (920, 275, 299, 307),
                (936, 273, 304, 309), (952, 273, 307, 307),
                (968, 277, 305, 306), (983, 282, 301, 305),
                (997, 289, 297, 303), (1011, 298, 298, 302)
            ]),
            EyePatch(image: original, landmarks: [
                (1125, 299, 299, 302), (1139, 290, 297, 303),
                (1153, 282, 299, 305), (1168, 276, 304, 307),
                (1184, 273, 307, 308), (1200, 274, 304, 309),
                (1216, 275, 299, 308), (1231, 275, 291, 305),
                (1247, 274, 280, 301), (1261, 272, 272, 299)
            ])
        ]
        guard let folder = bundle.resourceURL?.appendingPathComponent("HairRig"),
              let model = try? HairLayer.loadModel(in: folder) else { return nil }
        hairLayers = model
        platePixels = closed.pixels
        plate = closed.image
    }

    private static func load(_ name: String, from bundle: Bundle) -> CGImage? {
        guard let url = bundle.url(forResource: name, withExtension: "png"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    fileprivate static func rasterize(_ image: CGImage) -> (image: CGImage, pixels: Data)? {
        guard let buffer = CGContext(data: nil, width: image.width, height: image.height,
            bitsPerComponent: 8, bytesPerRow: image.width * 4, space: colorSpace,
            bitmapInfo: bitmapInfo.rawValue), let bytes = buffer.data else { return nil }
        buffer.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let rendered = buffer.makeImage() else { return nil }
        return (rendered, Data(bytes: bytes, count: image.width * image.height * 4))
    }

    fileprivate static func rgbaImage(_ data: Data, width: Int, height: Int) -> CGImage? {
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: width * 4, space: colorSpace, bitmapInfo: bitmapInfo,
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    private func makeSkyMask() -> CGImage? {
        let width = image.width
        let height = image.height
        let skyWidth = Int(Double(width) * 0.57)
        var mask = Data(count: width * height * 4)
        mask.withUnsafeMutableBytes { maskBytes in
            platePixels.withUnsafeBytes { pixelBytes in
                let out = maskBytes.bindMemory(to: UInt8.self)
                let source = pixelBytes.bindMemory(to: UInt8.self)
                for row in 0..<height {
                    for x in 0..<skyWidth {
                        let offset = (row * width + x) * 4
                        let peak = max(source[offset], source[offset + 1], source[offset + 2])
                        // Keep the burst in the night sky, behind the wings and hair.
                        let alpha = (1 - ease(Double(peak), 12, 33))
                            * (1 - ease(Double(x), Double(width) * 0.47, Double(skyWidth)))
                        out[offset + 3] = UInt8((255 * alpha).rounded())
                    }
                }
            }
        }
        return Self.rgbaImage(mask, width: width, height: height)
    }

    func movingEyes(openness: Double) -> [(CGRect, CGImage)] {
        if openness >= 1 { return fullyOpenEyes }
        let offset = 0.045 * sin(.pi * openness)
        return eyePatches.enumerated().compactMap { index, patch in
            let amount = min(1, max(0, openness + (index == 0 ? offset : -offset)))
            return patch.render(closed: pixels, open: openEyePixels, imageWidth: image.width, openness: amount)
                .map { (patch.region, $0) }
        }
    }

    func movingHair(at time: Double, reactsToFireworks: Bool, frameRate: Double) -> [(CGRect, CGImage)] {
        let frame = Int((time * frameRate + 0.000_001).rounded(.down))
        let key = frame * 2 + (reactsToFireworks ? 1 : 0)
        if key == previousBeat { return previousFrame }
        let sampledTime = Double(frame) / frameRate
        let phase = sampledTime * 2.64
        let burstAge = reactsToFireworks ? sampledTime - fireworksTime : -1
        previousFrame = hairLayers.compactMap { layer in
            layer.render(phase: phase, burstAge: burstAge).map { (layer.region, $0) }
        }
        previousBeat = key
        return previousFrame
    }
}

final class FireworkPlate {
    private let directory: URL?
    private var loadedFrame: CGImage?
    private var loadedIndex = -1

    init(bundle: Bundle) {
        directory = bundle.resourceURL?.appendingPathComponent("Fireworks", isDirectory: true)
    }

    func frame(at time: Double) -> CGImage? {
        // The 96-frame Remotion composition begins on frame 225 of the main sequence.
        let index = Int(floor(time * 24 + 0.00001)) - 225
        guard (0..<96).contains(index), let directory else { return nil }
        if index == loadedIndex { return loadedFrame }
        let url = directory.appendingPathComponent(String(format: "impact-%03d.jpg", index))
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let frame = CGImageSourceCreateImageAtIndex(
                source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else { return nil }
        loadedFrame = frame
        loadedIndex = index
        return frame
    }
}

private struct EyePatch {
    private struct Column {
        let upper: Double
        let lower: Double
        let closed: Double
        let weight: Double
    }

    let region: CGRect
    private let columns: [Column]

    init(image: CGImage, landmarks: [(x: Double, upper: Double, lower: Double, closed: Double)]) {
        let scaleX = Double(image.width) / 1672
        let scaleY = Double(image.height) / 941
        let first = landmarks[0].x
        let last = landmarks[landmarks.count - 1].x
        let area = CGRect(x: (first - 8) * scaleX, y: 239 * scaleY,
                          width: (last - first + 16) * scaleX, height: 96 * scaleY).integral
        region = area
        columns = (0..<Int(area.width)).map { index in
            let x = (area.minX + Double(index)) / scaleX
            let right = landmarks.lastIndex { $0.x <= x } ?? 0
            let a = landmarks[min(right, landmarks.count - 2)]
            let b = landmarks[min(right + 1, landmarks.count - 1)]
            let t = min(1, max(0, (x - a.x) / (b.x - a.x)))
            let weight = ease(x, first - 7, first + 12) * (1 - ease(x, last - 10, last + 7))
            return Column(upper: (a.upper + (b.upper - a.upper) * t) * scaleY,
                          lower: (a.lower + (b.lower - a.lower) * t) * scaleY,
                          closed: (a.closed + (b.closed - a.closed) * t) * scaleY, weight: weight)
        }
    }

    func render(closed: Data, open: Data, imageWidth: Int, openness: Double) -> CGImage? {
        let width = Int(region.width)
        let height = Int(region.height)
        let left = Int(region.minX)
        let top = Int(region.minY)
        let appear = ease(openness, 0.005, 0.20)
        let lowerOpenness = ease(openness, 0.04, 0.92)
        let alignRestingLash = 1 - ease(openness, 0.14, 0.28)
        var output = Data(count: width * height * 4)

        output.withUnsafeMutableBytes { outputBytes in
            open.withUnsafeBytes { openBytes in
                closed.withUnsafeBytes { closedBytes in
                    let destination = outputBytes.bindMemory(to: UInt8.self)
                    let source = openBytes.bindMemory(to: UInt8.self)
                    let resting = closedBytes.bindMemory(to: UInt8.self)
                    for row in 0..<height {
                        let y = Double(top + row)
                        let vertical = ease(y, region.minY + 1, region.minY + 25)
                            * (1 - ease(y, region.maxY - 22, region.maxY - 1))
                        for (index, column) in columns.enumerated() {
                            let x = left + index
                            let upper = column.closed + (column.upper - column.closed) * openness
                            let lower = column.closed + (column.lower - column.closed) * lowerOpenness
                            let sourceY: Double

                            // Carry the original painted lashes with each lid, keeping the iris still.
                            if y <= upper {
                                let warp = ease(y, region.minY + 1, upper - 8)
                                sourceY = y - (upper - column.upper) * warp
                            } else if y >= lower {
                                let warp = 1 - ease(y, lower + 4, region.maxY - 1)
                                sourceY = y - (lower - column.lower) * warp
                            } else {
                                sourceY = min(column.lower, max(column.upper, y))
                            }
                            let startY = Int(sourceY)
                            let fraction = sourceY - Double(startY)
                            let near = (startY * imageWidth + x) * 4
                            let far = near + imageWidth * 4
                            let restingY = y - (upper - column.closed) * column.weight * alignRestingLash
                                * (1 - ease(abs(y - upper), 4, 22))
                            let restingRow = Int(restingY)
                            let restingFraction = restingY - Double(restingRow)
                            let base = (restingRow * imageWidth + x) * 4
                            let nextBase = base + imageWidth * 4
                            let offset = (row * width + index) * 4
                            let mix = column.weight * vertical * appear
                            for channel in 0..<3 {
                                let moved = Double(source[near + channel]) * (1 - fraction)
                                    + Double(source[far + channel]) * fraction
                                let original = Double(resting[base + channel]) * (1 - restingFraction)
                                    + Double(resting[nextBase + channel]) * restingFraction
                                destination[offset + channel] = UInt8((original + (moved - original) * mix).rounded())
                            }
                            destination[offset + 3] = 255
                        }
                    }
                }
            }
        }
        guard let provider = CGDataProvider(data: output as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: width * 4, space: Artwork.colorSpace, bitmapInfo: Artwork.bitmapInfo,
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

private struct HairLayer {
    let region: CGRect
    private let silhouette: Data
    private let weights: [Float]
    private let phaseOffset: Double
    private let direction: Double

    private struct Part: Decodable {
        let texture: String
        let x, y: Int
        let phase, side: Double
    }

    static func loadModel(in folder: URL) throws -> [HairLayer] {
        let parts = try JSONDecoder().decode([Part].self, from: Data(contentsOf: folder.appendingPathComponent("model.json")))
        return try parts.map { part in
            func load(_ suffix: String) throws -> (image: CGImage, pixels: Data) {
                let url = folder.appendingPathComponent(part.texture + suffix + ".png")
                guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                      let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
                      let raster = Artwork.rasterize(image) else { throw CocoaError(.fileReadCorruptFile) }
                return raster
            }
            let texture = try load("")
            let weight = try load("-weight")
            guard texture.image.width == weight.image.width, texture.image.height == weight.image.height
            else { throw CocoaError(.fileReadCorruptFile) }
            let influence = stride(from: 0, to: weight.pixels.count, by: 4).map { Float(weight.pixels[$0]) / 8 }
            return HairLayer(region: CGRect(x: part.x, y: part.y, width: texture.image.width, height: texture.image.height),
                             silhouette: texture.pixels, weights: influence, phaseOffset: part.phase, direction: part.side)
        }
    }

    func render(phase: Double, burstAge: Double) -> CGImage? {
        let width = Int(region.width)
        let height = Int(region.height)
        let age = burstAge - (direction > 0 ? 0.035 : 0.12)
        let recoilTime = max(0, age - 0.185)
        let gust = ease(age, 0, 0.185) * exp(-2.0 * recoilTime) * cos(8.35 * recoilTime)
        let passingLight = 0.27 * ease(burstAge, -3.57, -3.21)
            * (1 - ease(burstAge, -3.14, -2.67))
        let wind = phase * 0.82 + phaseOffset
        let throwX = (gust + passingLight) * direction * 0.65
        let throwY = (gust + passingLight) * 0.46
        let vertical = (0..<width).map { column in
            0.62 * cos(wind + (region.minX + Double(column)) * 0.005) - throwY
        }
        var output = silhouette

        output.withUnsafeMutableBytes { outputBytes in
            silhouette.withUnsafeBytes { sourceBytes in
                let dest = outputBytes.bindMemory(to: UInt8.self)
                let pixels = sourceBytes.bindMemory(to: UInt8.self)
                for row in 0..<height {
                    let y = region.minY + Double(row)
                    let horizontal = 0.86 * sin(wind - y * 0.006) + throwX
                    for column in 0..<width {
                        let index = row * width + column
                        let weight = Double(weights[index])
                        if weight < 0.1 { continue }
                        let sx = max(0, min(Double(width) - 1.001, Double(column) + weight * horizontal))
                        let sy = max(0, min(Double(height) - 1.001, Double(row) + weight * vertical[column]))
                        let ix = Int(sx)
                        let iy = Int(sy)
                        let dx = sx - Double(ix)
                        let dy = sy - Double(iy)
                        let a = (iy * width + ix) * 4
                        let b = a + width * 4
                        for channel in 0..<4 {
                            let near = Double(pixels[a + channel]) * (1 - dx) + Double(pixels[a + 4 + channel]) * dx
                            let far = Double(pixels[b + channel]) * (1 - dx) + Double(pixels[b + 4 + channel]) * dx
                            dest[index * 4 + channel] = UInt8((near * (1 - dy) + far * dy).rounded())
                        }
                    }
                }
            }
        }
        return Artwork.rgbaImage(output, width: width, height: height)
    }
}

final class IntroView: NSView {
    enum ExportPlate { case actor, line }
    let artwork: Artwork
    var startedAt = CACurrentMediaTime()
    var isBackground = false
    var fixedTime: Double?
    var exportPlate: ExportPlate?
    var hairFrameRate = 30.0
    private var filmLayer: AVPlayerLayer?
    private var backgroundUnderFilm = false
    var filmIsReady: Bool { filmLayer?.isReadyForDisplay ?? true }
    override var isFlipped: Bool { true }

    init(artwork: Artwork) {
        self.artwork = artwork
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        filmLayer?.frame = bounds
        CATransaction.commit()
    }

    func attachFilm(_ player: AVPlayer) {
        let video = AVPlayerLayer(player: player)
        video.videoGravity = .resizeAspectFill
        video.frame = bounds
        layer?.addSublayer(video)
        filmLayer = video
    }

    func detachFilm() {
        filmLayer?.player = nil
        filmLayer?.removeFromSuperlayer()
        filmLayer = nil
        backgroundUnderFilm = false
        needsDisplay = true
    }

    func prepareBackground() {
        guard !backgroundUnderFilm else { return }
        backgroundUnderFilm = true
        needsDisplay = true
    }

    func setFilmOpacity(_ opacity: Double) {
        guard let filmLayer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        filmLayer.opacity = Float(opacity)
        CATransaction.commit()
    }

    override func draw(_ dirtyRect: NSRect) {
        if filmLayer != nil && !backgroundUnderFilm { return }
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let time = fixedTime ?? CACurrentMediaTime() - startedAt
        let cover = max(bounds.width / Double(artwork.image.width), bounds.height / Double(artwork.image.height))
        let width = Double(artwork.image.width) * cover
        let height = Double(artwork.image.height) * cover
        let frame = CGRect(x: (bounds.width - width) * 0.5, y: (bounds.height - height) * 0.5,
                           width: width, height: height)
        midnight.setFill()
        bounds.fill()

        if let exportPlate {
            switch exportPlate {
            case .line:
                draw(artwork.lines, in: frame, context: context)
                drawRightWing(from: artwork.lines, in: frame, context: context)
            case .actor:
                let openness = 0.16 * ease(time, 5.08, 7.28) + 0.84 * ease(time, 5.29, 5.93)
                drawColor(in: frame, opacity: 1, eyes: openness, time: time, context: context)
            }
            return
        }

        if isBackground || backgroundUnderFilm {
            drawColor(in: frame, opacity: 1, eyes: 1, time: time, context: context)
            drawConstellation(in: frame, time: time, progress: 1, intensity: 0.60, context: context)
            return
        }

        let color = ease(time, 2.35, 3.52)
        if color < 1 {
            drawSketch(in: frame, time: time, context: context)
        }
        if color > 0 {
            let openness = 0.26 * ease(time, 5.08, 7.28) + 0.74 * ease(time, 5.40, 6.66)
            drawColor(in: frame, opacity: color, eyes: openness, time: time, context: context)
        }
        drawBlade(in: frame, time: time, context: context)
        drawConstellation(in: frame, time: time, progress: ease(time, 7.05, 9.78),
                          intensity: ease(time, 6.87, 7.85), context: context)
        drawSubtitles(at: time, context: context)
    }

    private func point(_ x: Double, _ y: Double, in frame: CGRect) -> CGPoint {
        CGPoint(x: frame.minX + x * frame.width, y: frame.minY + y * frame.height)
    }

    private func draw(_ image: CGImage, in frame: CGRect, context: CGContext) {
        context.saveGState()
        context.translateBy(x: frame.minX, y: frame.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(origin: .zero, size: frame.size))
        context.restoreGState()
    }

    private func drawSketch(in frame: CGRect, time: Double, context: CGContext) {
        let center = point(artwork.bladeX, 0.24, in: frame)
        let reveal = ease(time, 0.08, 2.65)
        guard reveal > 0 else { return }
        let farX = max(abs(center.x - bounds.minX), abs(bounds.maxX - center.x))
        let farY = max(abs(center.y - bounds.minY), abs(bounds.maxY - center.y))
        let radius = 10 + hypot(farX, farY) * 1.08 * reveal
        context.saveGState()
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        draw(artwork.lines, in: frame, context: context)
        drawRightWing(from: artwork.lines, in: frame, context: context)
        context.setBlendMode(.destinationIn)
        radial(at: center, radius: radius, colors: [
            NSColor.white, NSColor.white, NSColor.white.withAlphaComponent(0.22), NSColor.clear
        ], stops: [0, 0.86, 0.95, 1], options: [.drawsAfterEndLocation], context: context)
        context.endTransparencyLayer()
        context.restoreGState()

        let glow = ease(time, 0.10, 0.35) * (1 - ease(time, 0.76, 1.6))
        if glow > 0.001 {
            sparkle(at: center, radius: 8 * glow + 2, strength: glow, context: context)
        }

        let bloom = ease(time, 2.10, 2.53) * (1 - ease(time, 2.62, 3.15))
        if bloom > 0.001 {
            context.saveGState()
            context.setBlendMode(.screen)
            radial(at: center, radius: frame.width * 0.38, colors: [
                starlightColor.withAlphaComponent(0.55 * bloom),
                starlightColor.withAlphaComponent(0.13 * bloom),
                starlightColor.withAlphaComponent(0)
            ], stops: [0, 0.18, 1], context: context)
            context.restoreGState()
        }
    }

    private func drawColor(in frame: CGRect, opacity: Double, eyes: Double, time: Double, context: CGContext) {
        let xScale = frame.width / Double(artwork.image.width)
        let yScale = frame.height / Double(artwork.image.height)
        context.saveGState()
        context.setAlpha(opacity)
        if opacity < 1 { context.beginTransparencyLayer(auxiliaryInfo: nil) }
        context.interpolationQuality = .high
        draw(artwork.plate, in: frame, context: context)
        let playsFireworks = !isBackground && !backgroundUnderFilm
        if playsFireworks && exportPlate == nil {
            drawFireworks(in: frame, time: time, context: context)
        }
        for (patch, image) in artwork.movingHair(at: time, reactsToFireworks: playsFireworks,
                                                 frameRate: hairFrameRate) {
            let rect = CGRect(x: frame.minX + patch.minX * xScale, y: frame.minY + patch.minY * yScale,
                              width: patch.width * xScale, height: patch.height * yScale)
            draw(image, in: rect, context: context)
        }
        drawRightWing(from: artwork.image, in: frame, context: context)
        if eyes > 0.001 {
            for (patch, image) in artwork.movingEyes(openness: eyes) {
                let rect = CGRect(x: frame.minX + patch.minX * xScale, y: frame.minY + patch.minY * yScale,
                                  width: patch.width * xScale, height: patch.height * yScale)
                draw(image, in: rect, context: context)
            }
        }
        if playsFireworks && exportPlate == nil {
            drawFireworkLight(in: frame, time: time, context: context)
        }
        if opacity < 1 { context.endTransparencyLayer() }
        context.restoreGState()
    }

    private func drawRightWing(from image: CGImage, in frame: CGRect, context: CGContext) {
        let axis = point(artwork.bladeX, 0, in: frame).x
        context.saveGState()
        context.translateBy(x: 2 * axis, y: 0)
        context.scaleBy(x: -1, y: 1)

        // Reflect the painted left wing about the blade. The frame crops its outer span.
        let contour = CGMutablePath()
        contour.move(to: point(0.260, 0.421, in: frame))
        contour.addCurve(to: point(0.323, 0.407, in: frame),
                         control1: point(0.283, 0.408, in: frame), control2: point(0.306, 0.385, in: frame))
        contour.addCurve(to: point(0.283, 0.501, in: frame),
                         control1: point(0.302, 0.397, in: frame), control2: point(0.278, 0.447, in: frame))
        contour.addCurve(to: point(0.299, 0.569, in: frame),
                         control1: point(0.282, 0.521, in: frame), control2: point(0.291, 0.546, in: frame))
        contour.addLine(to: point(0.260, 0.569, in: frame))
        contour.closeSubpath()
        context.addPath(contour)
        context.clip()
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        draw(image, in: frame, context: context)
        if let fade = CGGradient(colorsSpace: Artwork.colorSpace,
                                 colors: [NSColor.white.cgColor, NSColor.clear.cgColor] as CFArray,
                                 locations: [0, 1]) {
            context.setBlendMode(.destinationIn)
            context.drawLinearGradient(fade, start: point(0.28, 0.50, in: frame), end: point(0.28, 0.568, in: frame),
                                       options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        context.endTransparencyLayer()
        context.restoreGState()
    }

    private func radial(at center: CGPoint, radius: Double, colors: [NSColor], stops: [CGFloat],
                        options: CGGradientDrawingOptions = [], context: CGContext) {
        let components = colors.map(\.cgColor) as CFArray
        guard let gradient = CGGradient(colorsSpace: Artwork.colorSpace, colors: components, locations: stops) else { return }
        context.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center,
                                   endRadius: radius, options: options)
    }

    private func drawBlade(in frame: CGRect, time: Double, context: CGContext) {
        let strength = ease(time, 4.38, 5.16) * (1 - ease(time, 5.68, 6.78))
        let guardPoint = point(artwork.bladeX, artwork.hiltY, in: frame)
        let tip = point(artwork.bladeX, -0.01, in: frame)
        guard strength > 0.001 else { return }
        let travel = ease(time, 4.38, 5.48)
        let glint = CGPoint(x: tip.x, y: guardPoint.y + (tip.y - guardPoint.y) * travel)
        let flash = ease(time, 4.96, 5.22) * (1 - ease(time, 5.24, 5.64))
        let silver = NSColor(red: 0.72, green: 0.85, blue: 1, alpha: 1)
        context.saveGState()
        context.setBlendMode(.screen)
        context.setLineCap(.round)
        let edges = [artwork.bladeX - 0.026, artwork.bladeX + 0.026]
        for x in edges {
            let base = point(x, artwork.hiltY - 0.04, in: frame)
            let top = CGPoint(x: base.x, y: glint.y)
            context.beginPath()
            context.move(to: base)
            context.addLine(to: top)
            context.setLineWidth(max(1, frame.width * 0.0021))
            context.setStrokeColor(silver.withAlphaComponent(0.54 * strength).cgColor)
            context.setShadow(offset: .zero, blur: 15, color: silver.withAlphaComponent(strength).cgColor)
            context.strokePath()
        }
        context.setShadow(offset: .zero, blur: 0, color: nil)
        radial(at: glint, radius: frame.width * (0.052 + flash * 0.19), colors: [
            NSColor.white.withAlphaComponent(0.85 * strength),
            silver.withAlphaComponent(0.29 * strength), silver.withAlphaComponent(0)
        ], stops: [0, 0.12, 1], context: context)
        sparkle(at: glint, radius: frame.width * (0.01 + 0.066 * flash), strength: strength, context: context)
        if flash > 0.001 {
            context.beginPath()
            context.move(to: CGPoint(x: glint.x - frame.width * 0.29, y: glint.y + frame.height * 0.16))
            context.addLine(to: CGPoint(x: glint.x + frame.width * 0.24, y: glint.y - frame.height * 0.13))
            context.setLineWidth(max(1, frame.width * 0.0029))
            context.setShadow(offset: .zero, blur: 18, color: silver.cgColor)
            context.setStrokeColor(NSColor.white.withAlphaComponent(0.68 * flash).cgColor)
            context.strokePath()
        }
        context.restoreGState()
    }

    private func sparkle(at center: CGPoint, radius: Double, strength: Double, context: CGContext) {
        guard strength > 0.001 else { return }
        context.saveGState()
        context.setBlendMode(.screen)
        context.translateBy(x: center.x, y: center.y)
        context.setShadow(offset: .zero, blur: radius * 0.40 + 3, color: starlightColor.cgColor)
        let star = CGMutablePath()
        star.move(to: CGPoint(x: 0, y: -radius))
        star.addLine(to: CGPoint(x: radius * 0.11, y: -radius * 0.10))
        star.addLine(to: CGPoint(x: radius * 1.30, y: 0))
        star.addLine(to: CGPoint(x: radius * 0.11, y: radius * 0.10))
        star.addLine(to: CGPoint(x: 0, y: radius))
        star.addLine(to: CGPoint(x: -radius * 0.11, y: radius * 0.10))
        star.addLine(to: CGPoint(x: -radius * 1.30, y: 0))
        star.addLine(to: CGPoint(x: -radius * 0.11, y: -radius * 0.10))
        star.closeSubpath()
        context.addPath(star)
        context.setFillColor(NSColor.white.withAlphaComponent(strength).cgColor)
        context.fillPath()
        context.restoreGState()
    }

    private func drawFireworks(in frame: CGRect, time: Double, context: CGContext) {
        guard let effect = artwork.fireworks.frame(at: time), let skyMask = artwork.skyMask else { return }
        let field = CGRect(x: frame.minX, y: frame.minY, width: frame.width * 0.60, height: frame.height)
        context.saveGState()
        context.clip(to: frame)
        context.setBlendMode(.screen)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        draw(effect, in: field, context: context)
        context.setBlendMode(.destinationIn)
        draw(skyMask, in: frame, context: context)
        context.endTransparencyLayer()
        context.restoreGState()
    }

    private func drawFireworkLight(in frame: CGRect, time: Double, context: CGContext) {
        let age = time - fireworksTime
        guard age >= 0, age < 0.67 else { return }
        let strength = ease(age, 0, 0.055) * (1 - ease(age, 0.19, 0.67))
        let color = NSColor(red: 0.75, green: 0.61, blue: 1, alpha: 1)
        context.saveGState()
        context.setBlendMode(.screen)
        radial(at: point(0.188, 0.239, in: frame), radius: frame.width * 0.44, colors: [
            color.withAlphaComponent(0.14 * strength),
            color.withAlphaComponent(0.077 * strength), NSColor.clear
        ], stops: [0, 0.58, 1], context: context)
        context.restoreGState()
    }

    private func drawConstellation(in frame: CGRect, time: Double, progress: Double,
                                   intensity: Double, context: CGContext) {
        guard intensity > 0.001 else { return }
        let points = artwork.stars.map { point($0.x, $0.y, in: frame) }
        let route = progress * Double(points.count - 1)
        let scale = max(0.48, frame.width / 1280)
        context.saveGState()
        context.setBlendMode(.screen)
        context.setLineCap(.round)

        for index in 0..<(points.count - 1) {
            let segment = max(0, min(1, route - Double(index)))
            if segment <= 0 { break }
            let a = points[index]
            let b = points[index + 1]
            let head = CGPoint(x: a.x + (b.x - a.x) * segment, y: a.y + (b.y - a.y) * segment)
            context.beginPath()
            context.move(to: a)
            context.addLine(to: head)
            context.setStrokeColor(starlightColor.withAlphaComponent(0.69 * intensity).cgColor)
            context.setLineWidth(1.35 * scale)
            context.setShadow(offset: .zero, blur: 9 * scale, color: starlightColor.cgColor)
            context.strokePath()
            if segment < 1 { sparkle(at: head, radius: 7 * scale, strength: intensity, context: context) }
        }

        for (index, position) in points.enumerated() {
            let visible = index == 0 ? 1 : ease(route, Double(index) - 0.06, Double(index))
            if visible == 0 { break }
            let shimmer = 0.76 + 0.23 * sin(time * 3.2 + Double(index))
            let radius = (index == 2 ? 15.0 : 8.0) * scale * shimmer
            sparkle(at: position, radius: radius, strength: visible * intensity, context: context)
        }

        context.setShadow(offset: .zero, blur: 0, color: nil)
        for index in 0..<36 {
            let baseX = Double((index * 59 + 17) % 137) / 137.0 * 0.55
            let baseY = Double((index * 83 + 37) % 151) / 151.0 * 0.64
            let vertical = baseY - time * (0.007 + Double(index % 5) * 0.0018)
            let y = (vertical - floor(vertical)) * 0.67
            let x = baseX + sin(time * 0.5 + Double(index)) * 0.010
            let shimmer = 0.22 + 0.16 * sin(Double(index) * 2.4 + time * 1.9)
            let p = point(x, y, in: frame)
            let diameter = (index.isMultiple(of: 7) ? 2.6 : 1.2) * scale
            context.setFillColor(starlightColor.withAlphaComponent(shimmer * intensity).cgColor)
            context.fillEllipse(in: CGRect(x: p.x, y: p.y, width: diameter, height: diameter))
        }
        context.restoreGState()
    }

    private func drawSubtitles(at time: Double, context: CGContext) {
        for cue in subtitles {
            let opacity = ease(time, cue.start - 0.12, cue.start + 0.09)
                * (1 - ease(time, cue.end - 0.13, cue.end + 0.11))
            if opacity <= 0.001 { continue }
            let scale = max(0.6, min(bounds.width / 1280, bounds.height / 720))
            let font = NSFont(name: "Georgia-Italic", size: 33 * scale)
                ?? NSFont.systemFont(ofSize: 33 * scale, weight: .medium)
            let shadow = NSShadow()
            shadow.shadowBlurRadius = 5.8 * scale
            shadow.shadowOffset = CGSize(width: 0, height: -1.5 * scale)
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.92 * opacity)
            if let shading = CGGradient(colorsSpace: Artwork.colorSpace,
                    colors: [NSColor.clear.cgColor, NSColor.black.withAlphaComponent(0.48 * opacity).cgColor,
                             NSColor.clear.cgColor] as CFArray, locations: [0, 0.48, 1]) {
                context.drawLinearGradient(shading,
                    start: CGPoint(x: bounds.midX, y: bounds.height * 0.715),
                    end: CGPoint(x: bounds.midX, y: bounds.height * 0.985), options: [])
            }
            let text = NSAttributedString(string: cue.line, attributes: [
                .font: font, .foregroundColor: NSColor.white.withAlphaComponent(opacity),
                .shadow: shadow, .kern: 0.9 * scale
            ])
            let size = text.size()
            text.draw(at: CGPoint(x: bounds.midX - size.width / 2, y: bounds.height * 0.845 - size.height / 2))
        }
    }
}

final class Overlay: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class BootApp: NSObject, NSApplicationDelegate {
    private let workspace = NSWorkspace.shared
    private let settings = UserDefaults.standard
    private var status: NSStatusItem!
    private var artwork: Artwork?
    private var overlay: Overlay?
    private var canvas: IntroView?
    private var sound: AVAudioPlayer?
    private var moviePlayer: AVPlayer?
    private var filmEndObserver: NSObjectProtocol?
    private var started = Set<pid_t>()
    private var trackedPID: pid_t?
    private var isPreview = false
    private var nextWindowScan = 0.0
    private var nextBackgroundFrame = 0.0
    private var timer: Timer?

    private var autoPlay: Bool { settings.bool(forKey: "introEnabled") }
    private var background: Bool { settings.bool(forKey: "backgroundEnabled") }
    private var opacity: Double { settings.double(forKey: "opacity") }
    private var volume: Double { settings.double(forKey: "volume") }

    func applicationDidFinishLaunching(_ notification: Notification) {
        settings.register(defaults: ["introEnabled": true, "backgroundEnabled": true, "opacity": 0.12, "volume": 0.30])
        artwork = Artwork(bundle: .main)
        if let url = Bundle.main.url(forResource: "Chime", withExtension: "wav") {
            sound = try? AVAudioPlayer(contentsOf: url)
            sound?.prepareToPlay()
        }
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: "ChatGPT 开场动画")
        status.button?.toolTip = "ChatGPT 开场动画"
        refreshMenu()

        let center = workspace.notificationCenter
        center.addObserver(self, selector: #selector(activationChanged(_:)), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        center.addObserver(self, selector: #selector(appTerminated(_:)), name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        center.addObserver(self, selector: #selector(activationChanged(_:)), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)

        let clock = Timer(timeInterval: 1.0 / 60, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        timer = clock
        RunLoop.main.add(clock, forMode: .common)
        if CommandLine.arguments.contains("--preview") {
            showStandalone()
        } else {
            tick()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        replay()
        return false
    }

    private func item(_ title: String, _ action: Selector? = nil) -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: action, keyEquivalent: "")
        if action != nil { entry.target = self }
        return entry
    }

    private func refreshMenu() {
        let menu = NSMenu()
        menu.addItem(item("ChatGPT 开场动画"))
        menu.addItem(.separator())
        menu.addItem(item("选择开场 MP4…", #selector(chooseMovie)))
        if FileManager.default.fileExists(atPath: customMovie.path) {
            menu.addItem(item("恢复默认开场", #selector(restoreMovie)))
        }
        menu.addItem(item("打开 ChatGPT 并播放", #selector(openChatGPT)))
        menu.addItem(item("重播开场", #selector(replay)))
        menu.addItem(item("单独预览", #selector(showStandalone)))
        menu.addItem(item("跳过开场", #selector(skip)))
        menu.addItem(.separator())

        let launch = item("ChatGPT 启动时播放", #selector(toggleIntro))
        launch.state = autoPlay ? .on : .off
        menu.addItem(launch)
        let loop = item("播放后保留动态背景", #selector(toggleBackground))
        loop.state = background ? .on : .off
        menu.addItem(loop)
        menu.addItem(percentMenu("背景浓度", values: [6, 12, 15, 20, 30, 45], current: opacity, action: #selector(changeOpacity(_:))))
        menu.addItem(percentMenu("开场音量", values: [0, 15, 30, 50, 75, 100], current: volume, action: #selector(changeVolume(_:))))
        menu.addItem(.separator())
        menu.addItem(item("退出开场助手", #selector(quit)))
        status.menu = menu
    }

    private var customMovie: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("StarlightIntro/Opening.mp4")
    }

    @objc private func chooseMovie() {
        let panel = NSOpenPanel()
        panel.title = "选择开场 MP4"
        panel.allowedContentTypes = [.mpeg4Movie]
        panel.canChooseDirectories = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let source = panel.url else { return }
        do {
            let destination = customMovie
            let folder = destination.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let staged = folder.appendingPathComponent(UUID().uuidString + ".mp4")
            defer { try? FileManager.default.removeItem(at: staged) }
            try FileManager.default.copyItem(at: source, to: staged)
            let asset = AVURLAsset(url: staged)
            guard asset.isPlayable, asset.duration.seconds.isFinite, asset.duration.seconds > 0,
                  !asset.tracks(withMediaType: .video).isEmpty else {
                throw NSError(domain: "StarlightIntro", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: "请选择包含可播放视频轨道的 MP4 文件。"])
            }
            if FileManager.default.fileExists(atPath: destination.path) {
                _ = try FileManager.default.replaceItemAt(destination, withItemAt: staged)
            } else {
                try FileManager.default.moveItem(at: staged, to: destination)
            }
            refreshMenu()
            showStandalone()
        } catch { NSAlert(error: error).runModal() }
    }

    @objc private func restoreMovie() {
        do {
            if FileManager.default.fileExists(atPath: customMovie.path) {
                try FileManager.default.removeItem(at: customMovie)
            }
            refreshMenu()
            showStandalone()
        } catch { NSAlert(error: error).runModal() }
    }

    private func percentMenu(_ title: String, values: [Int], current: Double, action: Selector) -> NSMenuItem {
        let entry = item(title)
        let submenu = NSMenu()
        for value in values {
            let choice = item("\(value)%", action)
            choice.tag = value
            choice.state = Int((current * 100).rounded()) == value ? .on : .off
            submenu.addItem(choice)
        }
        entry.submenu = submenu
        return entry
    }

    private func targetApp(_ app: NSRunningApplication?) -> NSRunningApplication? {
        guard let app, let id = app.bundleIdentifier, supportedApps.contains(id) else { return nil }
        return app
    }

    @objc private func activationChanged(_ notification: Notification? = nil) {
        nextWindowScan = 0
        tick()
    }

    @objc private func appTerminated(_ notification: Notification) {
        if let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
            started.remove(app.processIdentifier)
        }
        activationChanged()
    }

    private func windowFrame(for pid: pid_t) -> CGRect? {
        let keys = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        let screenTop = NSScreen.screens.first?.frame.maxY ?? 0
        for window in keys ?? [] {
            guard window[kCGWindowOwnerPID as String] as? Int32 == pid,
                  window[kCGWindowLayer as String] as? Int == 0,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  rect.width >= 420, rect.height >= 280 else { continue }
            return CGRect(x: rect.minX, y: screenTop - rect.maxY, width: rect.width, height: rect.height)
        }
        return nil
    }

    @objc private func tick() {
        let now = CACurrentMediaTime()
        if !isPreview, now >= nextWindowScan {
            nextWindowScan = now + 0.14
            synchronizeWithChatGPT()
        }
        guard let overlay, let canvas, overlay.isVisible else { return }
        if canvas.isBackground {
            refreshBackground(canvas, at: now)
            return
        }
        let time = moviePlayer.map { $0.currentTime().seconds } ?? (now - canvas.startedAt)
        guard time.isFinite, canvas.filmIsReady else { return }
        let mediaDuration = moviePlayer?.currentItem?.duration.seconds
        if let mediaDuration, !mediaDuration.isFinite { return }
        let duration = mediaDuration ?? introDuration
        let fadeStart = max(0, duration - min(1.25, duration * 0.20))
        if time >= duration {
            finishIntro()
            return
        }
        let keepBackground = !isPreview && background
        let progress = ease(time, fadeStart, duration)
        let outgoing = 1 - progress
        let incoming = keepBackground ? opacity * progress : 0
        overlay.alphaValue = ease(time, 0, 0.17) * (outgoing + incoming)
        if moviePlayer != nil, keepBackground, time >= fadeStart - 0.12 {
            canvas.prepareBackground()
            refreshBackground(canvas, at: now)
            canvas.setFilmOpacity(outgoing / max(outgoing + incoming, .leastNonzeroMagnitude))
        } else if moviePlayer == nil {
            canvas.needsDisplay = true
        }
    }

    private func refreshBackground(_ view: IntroView, at time: Double) {
        let interval = 1.0 / view.hairFrameRate
        if nextBackgroundFrame == 0 { nextBackgroundFrame = time }
        let elapsed = time + 0.001 - nextBackgroundFrame
        guard elapsed >= 0 else { return }
        nextBackgroundFrame += (floor(elapsed / interval) + 1) * interval
        view.needsDisplay = true
    }

    private func synchronizeWithChatGPT() {
        guard let target = targetApp(workspace.frontmostApplication),
              let frame = windowFrame(for: target.processIdentifier) else {
            if overlay != nil { clearOverlay() }
            return
        }
        let pid = target.processIdentifier
        if trackedPID != pid { clearOverlay() }
        if let overlay {
            if overlay.frame != frame { overlay.setFrame(frame, display: true) }
            return
        }
        if autoPlay && !started.contains(pid) {
            started.insert(pid)
            show(frame: frame, pid: pid, asBackground: false)
        } else if background {
            show(frame: frame, pid: pid, asBackground: true)
        }
    }

    private func show(frame: CGRect, pid: pid_t?, asBackground: Bool) {
        clearOverlay()
        guard let artwork else { return }
        trackedPID = pid
        isPreview = pid == nil
        let panel = Overlay(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        panel.alphaValue = asBackground ? opacity : 0

        let view = IntroView(artwork: artwork)
        view.isBackground = asBackground
        view.wantsLayer = true
        view.layer?.cornerRadius = isPreview ? 16 : 11
        view.layer?.masksToBounds = true
        panel.contentView = view
        overlay = panel
        canvas = view
        panel.orderFrontRegardless()

        let film = FileManager.default.fileExists(atPath: customMovie.path) ? customMovie
            : Bundle.main.url(forResource: "CinematicIntro", withExtension: "mp4")
        if !asBackground, let film {
            let item = AVPlayerItem(url: film)
            let player = AVPlayer(playerItem: item)
            player.volume = Float(volume)
            item.preferredForwardBufferDuration = 1
            moviePlayer = player
            view.attachFilm(player)
            filmEndObserver = NotificationCenter.default.addObserver(
                forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main
            ) { [weak self, weak player] _ in
                guard let self, let player, self.moviePlayer === player else { return }
                self.finishIntro()
            }
            player.play()
        } else if !asBackground, volume > 0 {
            sound?.currentTime = 0
            sound?.volume = Float(volume)
            sound?.play()
        }
    }

    private func finishIntro() {
        guard !isPreview, background, let canvas, let overlay else {
            clearOverlay()
            return
        }
        canvas.isBackground = true
        stopFilm()
        overlay.alphaValue = opacity
        canvas.needsDisplay = true
    }

    private func stopFilm() {
        sound?.stop()
        if let filmEndObserver {
            NotificationCenter.default.removeObserver(filmEndObserver)
            self.filmEndObserver = nil
        }
        moviePlayer?.pause()
        moviePlayer = nil
        canvas?.detachFilm()
    }

    private func clearOverlay() {
        stopFilm()
        overlay?.orderOut(nil)
        overlay = nil
        canvas = nil
        trackedPID = nil
        isPreview = false
        nextBackgroundFrame = 0
    }

    @objc private func showStandalone() {
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        guard let frame = screen?.visibleFrame else { return }
        let width = min(1280, frame.width * 0.92, frame.height * 0.90 * 16 / 9)
        let height = width * 9 / 16
        show(frame: CGRect(x: frame.midX - width / 2, y: frame.midY - height / 2, width: width, height: height),
             pid: nil, asBackground: false)
    }

    @objc private func replay() {
        if let target = targetApp(workspace.frontmostApplication), let frame = windowFrame(for: target.processIdentifier) {
            started.insert(target.processIdentifier)
            show(frame: frame, pid: target.processIdentifier, asBackground: false)
        } else {
            showStandalone()
        }
    }

    @objc private func openChatGPT() {
        let url = ["com.openai.codex", "com.openai.chat", "com.openai.chatgpt"]
            .compactMap { workspace.urlForApplication(withBundleIdentifier: $0) }.first
        guard let url else { NSSound.beep(); return }
        workspace.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { [weak self] app, _ in
            DispatchQueue.main.async {
                guard let self, let app else { return }
                if let frame = self.windowFrame(for: app.processIdentifier) {
                    self.started.insert(app.processIdentifier)
                    self.show(frame: frame, pid: app.processIdentifier, asBackground: false)
                } else {
                    self.started.remove(app.processIdentifier)
                    self.activationChanged()
                }
            }
        }
    }

    @objc private func skip() {
        if canvas?.isBackground == false { finishIntro() }
    }

    @objc private func toggleIntro() {
        settings.set(!autoPlay, forKey: "introEnabled")
        refreshMenu()
    }

    @objc private func toggleBackground() {
        settings.set(!background, forKey: "backgroundEnabled")
        if !background, canvas?.isBackground == true { clearOverlay() }
        refreshMenu()
    }

    @objc private func changeOpacity(_ sender: NSMenuItem) {
        settings.set(Double(sender.tag) / 100, forKey: "opacity")
        if canvas?.isBackground == true { overlay?.alphaValue = opacity }
        refreshMenu()
    }

    @objc private func changeVolume(_ sender: NSMenuItem) {
        settings.set(Double(sender.tag) / 100, forKey: "volume")
        sound?.volume = Float(volume)
        moviePlayer?.volume = Float(volume)
        refreshMenu()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}

private func exportFrames(to folder: URL, actorPlates: Bool, width: Int, height: Int,
                          fps: Double) throws {
    guard let artwork = Artwork(bundle: .main),
          let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
        throw CocoaError(.fileReadCorruptFile)
    }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let view = IntroView(artwork: artwork)
    view.frame = CGRect(x: 0, y: 0, width: width, height: height)
    view.hairFrameRate = fps
    context.translateBy(x: 0, y: CGFloat(height))
    context.scaleBy(x: 1, y: -1)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
    if actorPlates {
        view.exportPlate = .line
        view.fixedTime = 0
        view.draw(view.bounds)
        guard let lines = context.makeImage(), let sky = artwork.skyMask,
              let lineData = NSBitmapImageRep(cgImage: lines).representation(using: .png, properties: [:]),
              let skyData = NSBitmapImageRep(cgImage: sky).representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try lineData.write(to: folder.appendingPathComponent("line.png"))
        try skyData.write(to: folder.appendingPathComponent("sky.png"))
        view.exportPlate = .actor
    }
    for index in 0..<Int(ceil(introDuration * fps - 0.000_01)) {
        let time = Double(index) / fps
        view.fixedTime = time
        view.draw(view.bounds)
        if !actorPlates {
            NSColor.black.withAlphaComponent(0.98 * ease(time, fadeStart, introDuration)).setFill()
            view.bounds.fill(using: .sourceOver)
        }
        guard let frame = context.makeImage(),
              let data = NSBitmapImageRep(cgImage: frame).representation(using: .jpeg,
                   properties: [.compressionFactor: actorPlates ? 0.98 : 0.93]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try data.write(to: folder.appendingPathComponent(String(format: "frame-%04d.jpg", index)))
    }
}

if CommandLine.arguments.count >= 3, ["--export", "--export-actor"].contains(CommandLine.arguments[1]) {
    let arguments = CommandLine.arguments
    let actorPlates = arguments[1] == "--export-actor"
    let (width, height, fps): (Int, Int, Double)
    if arguments.count == 3 {
        (width, height, fps) = (1280, 720, actorPlates ? 30 : 24)
    } else if actorPlates, arguments.count == 6,
              let w = Int(arguments[3]), w > 0, let h = Int(arguments[4]), h > 0,
              let rate = Double(arguments[5]), rate.isFinite, rate > 0 {
        (width, height, fps) = (w, h, rate)
    } else {
        fatalError("Usage: --export-actor <folder> [width height fps] or --export <folder>")
    }
    try exportFrames(to: URL(fileURLWithPath: arguments[2], isDirectory: true),
                     actorPlates: actorPlates, width: width, height: height, fps: fps)
    exit(0)
}
let app = NSApplication.shared
let delegate = BootApp()
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
