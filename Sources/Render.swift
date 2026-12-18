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
            throw Problem("Video fehlt – \(url.lastPathComponent)")
        }
        let (t, range) = try await track.load(.preferredTransform, .timeRange)
        transform = t
        origin = range.start.seconds
        reader = try AVAssetReader(asset: asset)
        output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ])
        output.alwaysCopiesSampleData = false
        reader.add(output)
        reader.timeRange = CMTimeRange(start: secondsTime(origin + max(0, start - 0.15)), end: range.end)
        guard reader.startReading() else { throw reader.error ?? Problem(url.lastPathComponent) }
        next = output.copyNextSampleBuffer()
    }

    func image(_ time: Double) throws -> CIImage {
        position = time
        while let sample = next, last == nil || sample.presentationTimeStamp.seconds <= time + origin + 0.00001 {
            if let buffer = sample.imageBuffer {
                let frame = CIImage(cvPixelBuffer: buffer)
                // Track matrices use top-left coordinates, Core Image uses bottom-left.
                let flip = CGAffineTransform(scaleX: 1, y: -1)
                last = frame.transformed(by: flip.concatenating(transform).concatenating(flip))
            }
            next = output.copyNextSampleBuffer()
        }
        if reader.status == .failed { throw reader.error ?? Problem("Videofehler") }
        guard let last else { throw Problem("Kein Videobild an dieser Position.") }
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
    private var streams: [UUID: VideoStream] = [:]
    private var photos: [UUID: CIImage] = [:]
    private var frames: [Int: [CGRect]] = [:]

    init(_ project: Project, width: Int) {
        self.project = project
        timeline = Timeline(project)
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
        else { throw Problem("Titelfolie kann nicht gezeichnet werden.") }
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
        guard let overlay = ctx.makeImage() else { throw Problem("Titelfolie fehlt.") }
        let result = CIImage(cgImage: overlay).composited(over: background)
        titleImage = result
        return result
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
        return image
    }

    func frame(_ time: Double, single: Int? = nil) async throws -> CIImage {
        let i = single ?? timeline.index(time)
        let entry = timeline.entries[i]
        let elapsed = time - entry.start
        let blend = single == nil && i > 0 && elapsed < entry.overlap && entry.overlap > 0
        let active = Set(project.slides[(blend ? i-1 : i)...i].flatMap { $0.clips.map(\.id) })
        photos = photos.filter { active.contains($0.key) }
        streams = streams.filter { active.contains($0.key) }
        let current = try await renderSlide(i, elapsed: elapsed)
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
        else { throw Problem("Vorschau konnte nicht berechnet werden.") }
        return cg
    }
}
