import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import AppKit
import CoreText

private final class VideoStream {
    let reader: AVAssetReader
    let output: AVAssetReaderTrackOutput
    let transform: CGAffineTransform
    let origin: Double
    var next: CMSampleBuffer?
    var last: CIImage?
    var position = -1.0

    init(_ url: URL, start: Double) async throws {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw Problem(L("Video fehlt – %@", url.lastPathComponent))
        }
        let (t, range, traits) = try await track.load(.preferredTransform, .timeRange, .mediaCharacteristics)
        transform = t
        origin = range.start.seconds
        reader = try AVAssetReader(asset: asset)
        // Preserve the HDR signal until the per-tile conversion, including on iPhone HLG clips.
        let format = traits.contains(.containsHDRVideo) ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange : kCVPixelFormatType_32BGRA
        output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: format
        ])
        output.alwaysCopiesSampleData = false
        reader.add(output)
        reader.timeRange = CMTimeRange(start: secondsTime(origin + max(0, start - 0.15)), end: range.end)
        guard reader.startReading() else { throw reader.error ?? Problem(url.lastPathComponent) }
        next = output.copyNextSampleBuffer()
    }

    // Convert each HDR tile before compositing. Otherwise Core Image can apply
    // the video's tone curve to the whole collage during a dissolve or fade.
    private static func sdrFrame(_ buffer: CVPixelBuffer) -> CIImage {
        guard #available(macOS 15, *) else {
            return CIImage(cvPixelBuffer: buffer, options: [.toneMapHDRtoSDR: true])
        }
        let source = CIImage(cvPixelBuffer: buffer, options: [.toneMapHDRtoSDR: false])
        guard source.colorSpace?.isHDR() == true else { return source }
        // Fixed shoulder for both HLG and PQ in the renderer's sRGB working space.
        // Bound specular highlights before any opacity/brightness operations.
        return source.applyingFilter("CIToneMapHeadroom", parameters: [
            "inputSourceHeadroom": 2.0, "inputTargetHeadroom": 1.0
        ]).applyingFilter("CIColorClamp")
    }

    func image(_ time: Double) throws -> CIImage {
        position = time
        while let sample = next, last == nil || sample.presentationTimeStamp.seconds <= time + origin + 0.00001 {
            if let buffer = sample.imageBuffer {
                let frame = Self.sdrFrame(buffer)
                // Track matrices use top-left coordinates, Core Image uses bottom-left.
                let flip = CGAffineTransform(scaleX: 1, y: -1)
                last = frame.transformed(by: flip.concatenating(transform).concatenating(flip))
            }
            next = output.copyNextSampleBuffer()
        }
        if reader.status == .failed { throw reader.error ?? Problem(L("Videofehler")) }
        guard let last else { throw Problem(L("Kein Videobild an dieser Position.")) }
        return last
    }
    deinit { reader.cancelReading() }
}

// Used serially by a single preview or export task. Keep only the overlapping slides.
final class Renderer {
    let project: Project
    let timeline: Timeline
    let presentation: SlidePresentation
    let bounds: CGRect
    let context = CIContext(options: [.cacheIntermediates: false, .workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!])
    let color = CGColorSpace(name: CGColorSpace.sRGB)!
    private var titleImage: CIImage?
    private let months: [Int: [String]]
    private var monthImages: [Int: CIImage] = [:]
    private var streams: [UUID: VideoStream] = [:]
    private var photos: [UUID: CIImage] = [:]
    private var frames: [Int: [Placement]] = [:]
    private var backing: CIImage?
    private var mounts: [UUID: CIImage] = [:]

    init(_ project: Project, width: Int) {
        self.project = project
        timeline = Timeline(project)
        presentation = SlidePresentation(project)
        months = project.monthLabels()
        bounds = CGRect(x: 0, y: 0, width: width, height: width * 9 / 16)
    }

    private func title(_ intro: Intro) async throws -> CIImage {
        if let titleImage { return titleImage }
        let background: CIImage
        if intro.photo, let first = project.media.first(where: { !$0.video }) ?? project.media.first {
            let photo = try await Media.thumbnail(first, size: Int(bounds.width * 1.4))
            let image = CIImage(cgImage: photo)
            let scale = max(bounds.width / image.extent.width, bounds.height / image.extent.height)
            let fill = image.transformed(by: CGAffineTransform(a: scale, b: 0, c: 0, d: scale,
                tx: bounds.midX - image.extent.midX * scale, ty: bounds.midY - image.extent.midY * scale))
            background = CIImage(color: CIColor(red: 0.02, green: 0.025, blue: 0.04, alpha: 0.52))
                .composited(over: fill).cropped(to: bounds)
        } else {
            background = CIImage(color: CIColor(red: 0.065, green: 0.071, blue: 0.093)).cropped(to: bounds)
        }
        guard let ctx = CGContext(data: nil, width: Int(bounds.width), height: Int(bounds.height),
                                  bitsPerComponent: 8, bytesPerRow: 0, space: color,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw Problem(L("Titelfolie kann nicht gezeichnet werden.")) }
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byWordWrapping
        let width = bounds.width * 0.84
        var size = bounds.height * 0.115
        while size > 1 {
            let attributed = NSAttributedString(string: intro.text, attributes: [
                .font: NSFont.systemFont(ofSize: size, weight: .semibold),
                .foregroundColor: NSColor.white, .paragraphStyle: style, .kern: -size * 0.025
            ])
            let setter = CTFramesetterCreateWithAttributedString(attributed)
            let fit = CTFramesetterSuggestFrameSizeWithConstraints(setter, CFRange(), nil,
                CGSize(width: width, height: .greatestFiniteMagnitude), nil)
            if fit.height < bounds.height * 0.75 {
                let box = CGRect(x: bounds.midX - width/2, y: bounds.midY - ceil(fit.height)/2 - 2,
                                 width: width, height: ceil(fit.height) + 4)
                let frame = CTFramesetterCreateFrame(setter, CFRange(), CGPath(rect: box, transform: nil), nil)
                CTFrameDraw(frame, ctx)
                break
            }
            size *= 0.88
        }
        guard let overlay = ctx.makeImage() else { throw Problem(L("Titelfolie fehlt.")) }
        let result = CIImage(cgImage: overlay).composited(over: background)
        titleImage = result
        return result
    }

    private func monthBadge(_ labels: [String]) throws -> CIImage {
        let unit = bounds.height / 1080
        let font = NSFont.systemFont(ofSize: 36 * unit, weight: .semibold)
        let lines = labels.map { label in
            CTLineCreateWithAttributedString(NSAttributedString(string: label,
                attributes: [.font: font, .foregroundColor: NSColor.white]))
        }
        let widths = lines.map { CTLineGetTypographicBounds($0, nil, nil, nil) }
        let w = ceil((widths.max() ?? 0) + 52 * unit)
        let h = ceil((CGFloat(labels.count) * 47 + 26) * unit)
        guard let ctx = CGContext(data: nil, width: Int(w), height: Int(h), bitsPerComponent: 8, bytesPerRow: 0,
                                  space: color, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw Problem(L("Monat kann nicht eingeblendet werden.")) }
        let radius = unit * 15
        ctx.setFillColor(red: 0.035, green: 0.04, blue: 0.055, alpha: 0.64)
        ctx.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: w, height: h),
                           cornerWidth: radius, cornerHeight: radius, transform: nil))
        ctx.fillPath()
        for (i, line) in lines.enumerated() {
            ctx.textPosition = CGPoint(x: w - widths[i] - 26 * unit, y: h - CGFloat(49 + 47 * i) * unit)
            CTLineDraw(line, ctx)
        }
        guard let cg = ctx.makeImage() else { throw Problem(L("Monat kann nicht gezeichnet werden.")) }
        return CIImage(cgImage: cg).transformed(by: CGAffineTransform(
            translationX: (bounds.width - w - 56 * unit).rounded(),
            y: (bounds.height - h - 48 * unit).rounded()))
    }

    private func background() throws -> CIImage {
        if let backing { return backing }
        let settings = project.settings
        var result = CIImage(color: CIColor(cgColor: settings.look.base)).cropped(to: bounds)
        if settings.look == .stack {
            let cg: CGImage?
            switch settings.surface {
            case .preset(let paper): cg = paper.texture()
            case .image(let url): cg = try Media.photo(url, pixels: Int(bounds.width * 1.4))
            }
            if let cg {
                let image = CIImage(cgImage: cg)
                let scale = max(bounds.width/image.extent.width, bounds.height/image.extent.height)
                let transform = CGAffineTransform(a: scale, b: 0, c: 0, d: scale,
                    tx: bounds.midX - image.extent.midX * scale, ty: bounds.midY - image.extent.midY * scale)
                result = image.clampedToExtent().transformed(by: transform).cropped(to: bounds).composited(over: result)
            }
        } else if settings.look == .slides {
            result = result.applyingFilter("CIVignette", parameters: [kCIInputIntensityKey: 0.6, kCIInputRadiusKey: 1])
        }
        backing = result
        return result
    }

    private func mount(_ id: UUID, card: CGRect, radius: Double) throws -> CIImage {
        if let existing = mounts[id] { return existing }
        let u = bounds.width / 1920
        let box = card.insetBy(dx: -42*u, dy: -42*u).integral
        guard let ctx = CGContext(data: nil, width: Int(box.width), height: Int(box.height),
            bitsPerComponent: 8, bytesPerRow: 0, space: color, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw Problem(L("Vorschau konnte nicht berechnet werden.")) }
        ctx.translateBy(x: -box.minX, y: -box.minY)
        ctx.setShadow(offset: CGSize(width: 3*u, height: -10*u), blur: 20*u,
                      color: CGColor(gray: 0, alpha: 0.48))
        ctx.setFillColor(red: 1, green: 0.989, blue: 0.95, alpha: 1)
        let path = CGPath(roundedRect: card, cornerWidth: radius, cornerHeight: radius, transform: nil)
        ctx.addPath(path)
        ctx.fillPath()
        if radius > 0 {
            ctx.setShadow(offset: .zero, blur: 0, color: nil)
            ctx.addPath(path)
            ctx.clip()
            let colors = [CGColor(gray: 0, alpha: 0.24), CGColor(gray: 0, alpha: 0)] as CFArray
            if let gradient = CGGradient(colorsSpace: nil, colors: colors, locations: nil) {
                ctx.drawLinearGradient(gradient, start: CGPoint(x: card.maxX, y: card.minY),
                                       end: CGPoint(x: card.minX, y: card.maxY), options: [])
            }
        }
        guard let cg = ctx.makeImage() else { throw Problem(L("Vorschau konnte nicht berechnet werden.")) }
        let result = CIImage(cgImage: cg).transformed(by: CGAffineTransform(translationX: box.minX, y: box.minY))
        mounts[id] = result
        return result
    }

    private func renderSlide(_ index: Int, elapsed: Double, entrance: Double = 1) async throws -> CIImage {
        let slide = project.slides[index], settings = project.settings
        if let intro = slide.intro { return try await title(intro) }
        let progress = min(1, max(0, elapsed / timeline.entries[index].duration))
        let scale = bounds.width / 16
        if frames[index] == nil { frames[index] = presentation.placements(for: slide) }
        var image = try background()
        func pixels(_ r: CGRect) -> CGRect {
            let x = (r.minX * scale).rounded(), y = (r.maxY * scale).rounded()
            return CGRect(x: x, y: bounds.height - y,
                          width: (r.maxX * scale).rounded() - x, height: y - (r.minY * scale).rounded())
        }
        for (i, clip) in slide.clips.enumerated() {
            try Task.checkCancellation()
            let frame = frames[index]![i]
            let rect = pixels(frame.photo)
            let source: CIImage
            if clip.video {
                let t = clip.start + min(max(0, elapsed), max(0, clip.seconds(settings) - 0.001))
                if let stream = streams[clip.id], t >= stream.position, t - stream.position < 1 {
                    source = try stream.image(t)
                } else {
                    let stream = try await VideoStream(clip.url, start: t)
                    streams[clip.id] = stream
                    source = try stream.image(t)
                }
            } else if let photo = photos[clip.id] {
                source = photo
            } else {
                let pixels = min(bounds.width * 1.8, max(rect.width, rect.height, rect.height * clip.aspect, rect.width / clip.aspect) * (1 + settings.movement))
                source = try autoreleasepool { CIImage(cgImage: try Media.photo(clip.url, pixels: Int(pixels.rounded(.up)))) }
                photos[clip.id] = source
            }
            let extent = source.extent
            let forward = (index + i).isMultiple(of: 2)
            let motion: Double
            var pan = 0.0
            let zoom = clip.video ? 0 : settings.movement
            switch settings.look {
            case .classic: motion = zoom * (forward ? progress : 1 - progress)
            case .gallery: motion = zoom * progress
            case .slides, .stack: motion = 0
            case .panorama:
                motion = zoom
                pan = rect.width * motion * 0.4 * cos(progress * .pi) * (index.isMultiple(of: 2) ? 1 : -1)
            }
            let fill = max(rect.width / extent.width, rect.height / extent.height)
            let fit = min(rect.width / extent.width, rect.height / extent.height)
            func centered(_ factor: Double) -> CGAffineTransform {
                CGAffineTransform(a: factor, b: 0, c: 0, d: factor,
                                  tx: rect.midX + pan - extent.midX * factor, ty: rect.midY - extent.midY * factor)
            }
            // Avoid cutting most of a portrait or panorama out of a wide or tall slot.
            var layer: CIImage
            if fit / fill < 0.58 {
                let shrink = 180 / bounds.height
                let background = source.clampedToExtent().transformed(by: centered(fill))
                    .transformed(by: CGAffineTransform(scaleX: shrink, y: shrink))
                    .applyingGaussianBlur(sigma: 7)
                    .transformed(by: CGAffineTransform(scaleX: 1 / shrink, y: 1 / shrink))
                    .applyingFilter("CIColorControls", parameters: [kCIInputBrightnessKey: -0.22, kCIInputSaturationKey: 0.65])
                    .cropped(to: rect)
                let tile = source.transformed(by: centered(fit * (1 + motion))).cropped(to: rect)
                layer = tile.composited(over: background)
            } else {
                let tile = source.clampedToExtent().transformed(by: centered(fill * (1 + motion))).cropped(to: rect)
                layer = tile
            }
            if settings.look == .slides || settings.look == .stack {
                let card = pixels(frame.card)
                let mat = try mount(clip.id, card: card, radius: frame.radius * scale)
                if settings.look == .slides {
                    let generator = CIFilter.roundedRectangleGenerator()
                    generator.extent = rect
                    generator.radius = Float(frame.radius * scale)
                    generator.color = .white
                    guard let mask = generator.outputImage else { throw Problem(L("Vorschau konnte nicht berechnet werden.")) }
                    layer = layer.applyingFilter("CIVignette", parameters: [kCIInputIntensityKey: 0.38, kCIInputRadiusKey: 1])
                        .applyingFilter("CIBlendWithAlphaMask", parameters: [kCIInputMaskImageKey: mask,
                            kCIInputBackgroundImageKey: CIImage.empty()]).cropped(to: rect)
                }
                layer = layer.composited(over: mat)
                if settings.look == .stack {
                    let delay = 0.10 * Double(i)
                    let t = min(1, max(0, (entrance - delay) / 0.7))
                    let drift = pow(1 - t, 3) - 0.06 * sin(.pi * t)
                    let side = frame.degrees < 0 ? -1.0 : 1.0
                    let angle = -(frame.degrees + side * 5 * drift) * .pi / 180
                    let tr = CGAffineTransform(translationX: card.midX + side * drift * card.width * 0.09,
                                               y: card.midY + drift * card.height * 0.20)
                        .rotated(by: angle).translatedBy(x: -card.midX, y: -card.midY)
                    layer = layer.transformed(by: tr)
                    if t < 0.5 {
                        layer = layer.applyingFilter("CIColorMatrix", parameters: [
                            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 2 * t)])
                    }
                }
            }
            image = layer.composited(over: image).cropped(to: bounds)
        }
        if let labels = months[index] {
            let duration = min(3, timeline.entries[index].duration)
            if elapsed < duration {
                if monthImages[index] == nil { monthImages[index] = try monthBadge(labels) }
                if let badge = monthImages[index] {
                    let opacity = min(1, (duration - elapsed) / min(0.4, duration * 0.2))
                    let faded = badge.applyingFilter("CIColorMatrix", parameters: [
                        "inputAVector": CIVector(x: 0, y: 0, z: 0, w: opacity)
                    ])
                    image = faded.composited(over: image)
                }
            }
        }
        return image
    }

    func frame(_ time: Double, single: Int? = nil) async throws -> CIImage {
        let i = single ?? timeline.index(time)
        let entry = timeline.entries[i]
        let elapsed = time - entry.start
        let blend = single == nil && i > 0 && elapsed < entry.overlap && entry.overlap > 0
        let active = Set(project.slides[(blend ? i-1 : i)...i].flatMap { $0.clips.map(\.id) })
        monthImages = monthImages.filter { $0.key == i || (blend && $0.key == i-1) }
        photos = photos.filter { active.contains($0.key) }
        streams = streams.filter { active.contains($0.key) }
        mounts = mounts.filter { active.contains($0.key) }
        let styled = blend && project.slides[i-1].intro == nil
        let t = blend ? max(0, elapsed / entry.overlap) : 1
        let current = try await renderSlide(i, elapsed: elapsed, entrance: styled ? t : 1)
        if single == nil, i == timeline.entries.count - 1, timeline.ending.picture > 0 {
            // Include the complete composition (collage, title and month badge).
            let remaining = timeline.duration - time
            let level = timeline.ending.brightness(remaining: remaining)
            if level < 1 {
                if level == 0 { return CIImage(color: .black).cropped(to: bounds) }
                return current.applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": CIVector(x: level, y: 0, z: 0, w: 0),
                    "inputGVector": CIVector(x: 0, y: level, z: 0, w: 0),
                    "inputBVector": CIVector(x: 0, y: 0, z: level, w: 0)
                ])
            }
        }
        guard blend else { return current }
        let previous = try await renderSlide(i-1, elapsed: time - timeline.entries[i-1].start)
        if styled && project.settings.look == .slides {
            // The projector shutter closes between slides. Never flash white.
            let level = min(1, abs(2*t - 1) * 1.55)
            return try background().applyingFilter("CIDissolveTransition", parameters: [
                kCIInputTargetImageKey: t < 0.5 ? previous : current,
                kCIInputTimeKey: level * level * (3 - 2 * level)
            ]).cropped(to: bounds)
        }
        return previous.applyingFilter("CIDissolveTransition", parameters: [
            kCIInputTargetImageKey: current, kCIInputTimeKey: t * t * (3 - 2 * t)
        ]).cropped(to: bounds)
    }

    func preview(_ time: Double, single: Int? = nil) async throws -> CGImage {
        let image = try await frame(time, single: single)
        guard let cg = context.createCGImage(image, from: bounds, format: .BGRA8, colorSpace: color)
        else { throw Problem(L("Vorschau konnte nicht berechnet werden.")) }
        return cg
    }
}
