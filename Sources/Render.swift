import AVFoundation
import CoreImage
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
    let bounds: CGRect
    let context = CIContext(options: [.cacheIntermediates: false, .workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!])
    let color = CGColorSpace(name: CGColorSpace.sRGB)!
    private var titleImage: CIImage?
    private let months: [Int: [String]]
    private var monthImages: [Int: CIImage] = [:]
    private var streams: [UUID: VideoStream] = [:]
    private var photos: [UUID: CIImage] = [:]
    private var frames: [Int: [CGRect]] = [:]

    init(_ project: Project, width: Int) {
        self.project = project
        timeline = Timeline(project)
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

    private func renderSlide(_ index: Int, elapsed: Double) async throws -> CIImage {
        let slide = project.slides[index], settings = project.settings
        if let intro = slide.intro { return try await title(intro) }
        let progress = min(1, max(0, elapsed / timeline.entries[index].duration))
        let scale = bounds.width / 16
        if frames[index] == nil { frames[index] = slide.frames }
        var image = CIImage(color: CIColor(red: 0.045, green: 0.048, blue: 0.057)).cropped(to: bounds)
        for (i, clip) in slide.clips.enumerated() {
            try Task.checkCancellation()
            let frame = frames[index]![i]
            let gap = settings.gap * bounds.height * 0.5
            let left = (frame.minX * scale + (frame.minX > 0.001 ? gap : 0)).rounded()
            let right = (frame.maxX * scale - (frame.maxX < 15.999 ? gap : 0)).rounded()
            let top = (frame.minY * scale + (frame.minY > 0.001 ? gap : 0)).rounded()
            let bottom = (frame.maxY * scale - (frame.maxY < 8.999 ? gap : 0)).rounded()
            let rect = CGRect(x: left, y: bounds.height - bottom, width: right - left, height: bottom - top)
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
                let pixels = min(bounds.width * 1.8, max(rect.width, rect.height, rect.height * clip.aspect, rect.width / clip.aspect) * (1 + settings.zoom))
                source = try autoreleasepool { CIImage(cgImage: try Media.photo(clip.url, pixels: Int(pixels.rounded(.up)))) }
                photos[clip.id] = source
            }
            let extent = source.extent
            let forward = (index + i).isMultiple(of: 2)
            let motion = clip.video ? 0 : settings.zoom * (forward ? progress : 1 - progress)
            let fill = max(rect.width / extent.width, rect.height / extent.height)
            let fit = min(rect.width / extent.width, rect.height / extent.height)
            func centered(_ factor: Double) -> CGAffineTransform {
                CGAffineTransform(a: factor, b: 0, c: 0, d: factor,
                                  tx: rect.midX - extent.midX * factor, ty: rect.midY - extent.midY * factor)
            }
            // Avoid cutting most of a portrait or panorama out of a wide or tall slot.
            if fit / fill < 0.58 {
                let shrink = 180 / bounds.height
                let background = source.clampedToExtent().transformed(by: centered(fill))
                    .transformed(by: CGAffineTransform(scaleX: shrink, y: shrink))
                    .applyingGaussianBlur(sigma: 7)
                    .transformed(by: CGAffineTransform(scaleX: 1 / shrink, y: 1 / shrink))
                    .applyingFilter("CIColorControls", parameters: [kCIInputBrightnessKey: -0.22, kCIInputSaturationKey: 0.65])
                    .cropped(to: rect)
                let tile = source.transformed(by: centered(fit * (1 + motion))).cropped(to: rect)
                image = tile.composited(over: background).composited(over: image)
            } else {
                let tile = source.clampedToExtent().transformed(by: centered(fill * (1 + motion))).cropped(to: rect)
                image = tile.composited(over: image)
            }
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
        let current = try await renderSlide(i, elapsed: elapsed)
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
        let t = elapsed / entry.overlap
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
