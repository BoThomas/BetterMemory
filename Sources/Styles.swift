import Foundation
import CoreGraphics

enum MemoryStyle: String, Codable, CaseIterable {
    case classic, gallery, slides, stack, panorama
    var name: String {
        switch self {
        case .classic: return L("Klassisch")
        case .gallery: return L("Galerie")
        case .slides: return L("Diaabend")
        case .stack: return L("Fotostapel")
        case .panorama: return L("Panorama")
        }
    }

    var base: CGColor {
        switch self {
        case .gallery: return CGColor(srgbRed: 1, green: 0.993, blue: 0.977, alpha: 1)
        case .slides: return CGColor(srgbRed: 0.115, green: 0.107, blue: 0.102, alpha: 1)
        default: return CGColor(srgbRed: 0.045, green: 0.048, blue: 0.057, alpha: 1)
        }
    }
}

enum Backdrop: Codable, Equatable, Hashable {
    case preset(Paper)
    case image(URL)
    var url: URL? { if case .image(let url) = self { return url }; return nil }
}

enum Paper: String, Codable, CaseIterable {
    case linen = "Leinen", paper = "Papier", sand = "Sand", oak = "Eiche"
    case cork = "Kork", sage = "Salbei", navy = "Nachtblau", charcoal = "Anthrazit"

    var tint: CGColor {
        let rgb: Int
        switch self {
        case .linen: rgb = 0xcbbda9
        case .paper: rgb = 0xf2eee6
        case .sand: rgb = 0xe7c69d
        case .oak: rgb = 0xb68255
        case .cork: rgb = 0xbd834c
        case .sage: rgb = 0x94a98d
        case .navy: rgb = 0x293f5c
        case .charcoal: rgb = 0x373638
        }
        return CGColor(srgbRed: Double(rgb >> 16) / 255, green: Double(rgb >> 8 & 255) / 255,
                       blue: Double(rgb & 255) / 255, alpha: 1)
    }

    // One deterministic texture per preset. Reuse it across previews and 4K frames.
    private static let textures: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.countLimit = 2
        return cache
    }()
    func texture() -> CGImage? {
        let key = rawValue as NSString
        if let texture = Self.textures.object(forKey: key) { return texture }
        let w = 1600, h = 900
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w*4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
            let pixels = ctx.data?.assumingMemoryBound(to: UInt8.self), let rgb = tint.components else { return nil }
        var state: UInt32 = 619
        let strength: Double = self == .cork ? 34 : self == .paper ? 9 : 5
        for y in 0..<h {
            for x in 0..<w {
                state = state &* 1664525 &+ 1013904223
                let noise = Double(state >> 24) / 255 - 0.5
                var shade = 14 - 20 * Double(x)/Double(w) - 13 * Double(y)/Double(h) + noise * strength
                switch self {
                case .linen:
                    shade += Double(x % 3 + y % 3 - 2) * 5 + noise * 12
                case .oak:
                    let grain = Double(y) * 0.63 + 4 * sin(Double(x) * 0.006 + Double(y) * 0.021)
                    shade += 7 * sin(grain) + 6 * cos(grain * 0.37) + 5 * sin(grain * 2.9)
                case .cork:
                    let spot = UInt32((x / 4) + (y / 3) * w) &* 2654435761
                    shade += Double(spot >> 24) * 0.17 - 22
                default: break
                }
                let p = pixels + (y * w + x) * 4
                for c in 0..<3 { p[c] = UInt8(clamping: Int(rgb[c] * 255 + shade)) }
            }
        }
        guard let result = ctx.makeImage() else { return nil }
        Self.textures.setObject(result, forKey: key)
        return result
    }
}

// The slide ID travels with the photos when a slide is moved. Use its bytes
// rather than hashValue, which is deliberately different on each app launch.
private struct StackVariation {
    private var state: UInt64
    private let splitX, splitY: Double
    var direction: Double

    init(_ id: UUID) {
        var seed = withUnsafeBytes(of: id.uuid) { bytes in
            bytes.reduce(UInt64(0)) { ($0 &* 257) &+ UInt64($1) }
        }
        splitX = Self.sample(&seed) * 0.055
        splitY = Self.sample(&seed) * 0.055
        direction = Self.sample(&seed) < 0 ? -1 : 1
        state = seed
    }

    private static func sample(_ seed: inout UInt64) -> Double {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return Double(seed >> 32) / Double(UInt32.max) * 2 - 1
    }

    // Shift shared dividers together, leaving the edges of the canvas fixed.
    func frame(_ box: CGRect) -> CGRect {
        func shift(_ x: Double, _ length: Double, _ amount: Double) -> Double {
            x + 4 * x * (1 - x / length) * amount
        }
        let x = shift(box.minX, Layout.canvas.width, splitX)
        let y = shift(box.minY, Layout.canvas.height, splitY)
        return CGRect(x: x, y: y, width: shift(box.maxX, Layout.canvas.width, splitX) - x,
                      height: shift(box.maxY, Layout.canvas.height, splitY) - y)
    }

    mutating func place(_ tile: inout Placement, index: Int, single: Bool) {
        let box = tile.card
        let sign: Double
        switch index {
        case 0: sign = direction
        case 1: sign = -direction
        default: sign = Self.sample(&state) < 0 ? -1 : 1
        }
        let limit = min(5.8, 55 / max(box.width, box.height))
        tile.degrees = sign * (1.3 + (limit - 1.3) * (1 + Self.sample(&state)) / 2)

        // Stagger parallel edges most along the axis that has room to move.
        let travelX = single ? min(1.6, (16 - box.width) * 0.4) : (box.width > 13 ? 0.62 : 0.18)
        let dx = Self.sample(&state) * travelX
        let dy = Self.sample(&state) * (box.height > 6.5 ? 0.52 : 0.13)
        let radians = abs(tile.degrees) * .pi / 180
        let insetX = (box.width * cos(radians) + box.height * sin(radians)) / 2 + 0.25
        let insetY = (box.height * cos(radians) + box.width * sin(radians)) / 2 + 0.25
        let cx = min(16 - insetX, max(insetX, box.midX + dx))
        let cy = min(9 - insetY, max(insetY, box.midY + dy))
        tile.card = box.offsetBy(dx: cx - box.midX, dy: cy - box.midY)
        let border = min(0.15, min(box.width, box.height) * 0.095)
        tile.photo = tile.card.insetBy(dx: border, dy: border)
        tile.photo.size.height -= border * 1.45
    }
}

// Top-left coordinates in the same 16 x 9 space as Layout. The canvas, miniature
// views, drop targets and renderer all use these same placements.
struct Placement: Equatable {
    var card: CGRect
    var photo: CGRect
    var degrees: Double = 0
    var radius: Double = 0

    init(_ frame: CGRect, count: Int, aspect: Double, settings: Settings) {
        let style = settings.look
        let margin: CGFloat
        let gap: CGFloat
        switch style {
        case .classic: margin = 0; gap = settings.gap * 9
        case .panorama: margin = 0; gap = 0
        case .gallery: margin = 0.58; gap = 0.2
        case .slides: margin = 0.78; gap = 0.32
        case .stack: margin = count == 1 ? 1 : 0.85; gap = -0.22
        }
        func edges(_ a: Double, _ b: Double, _ length: Double) -> (Double, Double) {
            let ratio = (length - 2 * margin) / length
            let start = margin + a * ratio + (a > 0.001 ? gap / 2 : 0)
            let end = margin + b * ratio - (b < length - 0.001 ? gap / 2 : 0)
            return (start, end - start)
        }
        let (x,w) = edges(frame.minX, frame.maxX, 16)
        let (y,h) = edges(frame.minY, frame.maxY, 9)
        card = CGRect(x: x, y: y, width: w, height: h)
        // Single portraits retain their print format instead of blurred sidebars.
        if count == 1 && (style == .slides || style == .stack || style == .gallery) {
            let ratio = max(0.35, min(4, aspect))
            if w/h > ratio * 1.18 {
                card = card.insetBy(dx: (w - h * ratio) / 2, dy: 0)
            } else if w/h < ratio / 1.18 {
                card = card.insetBy(dx: 0, dy: (h - w / ratio) / 2)
            }
        }
        photo = card
        if style == .slides {
            let border = min(0.25, min(w,h) * 0.12)
            photo = card.insetBy(dx: border, dy: border)
            radius = border * 0.53
        }
    }
}

struct SlidePresentation {
    var settings: Settings
    private var reversed: Set<UUID> = []

    init(_ project: Project) {
        settings = project.settings
        // Compute once per edit, independent of playback order, seeking or lazy thumbnails.
        // Each group size gets its own signed run length for the leading print.
        var runs = [Int: Int]()
        for slide in project.slides where !slide.clips.isEmpty {
            let count = slide.clips.count
            let run = runs[count, default: 0]
            var direction = Int(StackVariation(slide.id).direction)
            if run == 2 * direction {
                reversed.insert(slide.id)
                direction = -direction
            }
            runs[count] = run.signum() == direction ? run + direction : direction
        }
    }

    func placements(for slide: Slide, frames: [CGRect]? = nil) -> [Placement] {
        var stack = settings.look == .stack ? StackVariation(slide.id) : nil
        if reversed.contains(slide.id) { stack?.direction.negate() }
        return (frames ?? slide.frames).enumerated().map { i, frame in
            let adjusted = stack?.frame(frame) ?? frame
            var tile = Placement(adjusted, count: slide.clips.count, aspect: slide.clips[i].aspect, settings: settings)
            stack?.place(&tile, index: i, single: slide.clips.count == 1)
            return tile
        }
    }
}
