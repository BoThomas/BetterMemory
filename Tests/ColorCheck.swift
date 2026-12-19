import AVFoundation
import CoreImage

// The photo on the right stays fixed. The left tile dissolves from video to
// photo and back, then both tiles fade to black together.
func checkColor(in dir: URL) async throws {
    let url = dir.appendingPathComponent("patches.png")
    func photo() -> Clip { Clip(url: url, aspect: 8.0 / 9) }
    for curve in ["bt709", "arib-std-b67", "smpte2084"] {
        let video = try await Media.clip(dir.appendingPathComponent(curve + ".mov"))
        var repeatVideo = video
        repeatVideo.id = UUID()
        var p = Project(settings: Settings(still: 1, dissolve: 0.4, zoom: 0, gap: 0),
                        slides: [Slide(clips: [video, photo()]), Slide(clips: [photo(), photo()]),
                                 Slide(clips: [repeatVideo, photo()])])
        p.settings.transitions = FadeSettings(picture: 0.5, tail: 0)
        let renderer = Renderer(p, width: 640)
        func patches(_ image: CGImage) -> [Int] {
            var pixels = [UInt8](repeating: 0, count: 640 * 4)
            renderer.context.render(CIImage(cgImage: image), toBitmap: &pixels, rowBytes: pixels.count,
                                    bounds: CGRect(x: 0, y: 180, width: 640, height: 1),
                                    format: .RGBA8, colorSpace: renderer.color)
            return (0..<10).map { Int(pixels[($0 * 64 + 32) * 4]) }
        }
        let times = [0.2, 0.7, 0.8, 0.9, 1.1, 1.4, 1.65, 1.95, 2.15]
        func verify(_ frames: [[Int]], tolerance: Int) {
            let first = frames[0]
            precondition(first[8] > 220 && first[4] > 225)
            for frame in frames.prefix(7) {
                for i in 5..<10 { precondition(abs(frame[i] - first[i]) <= tolerance) }
                for i in 0..<5 {
                    let endpoints = [first[i], first[i + 5]]
                    precondition(frame[i] >= endpoints.min()! - tolerance && frame[i] <= endpoints.max()! + tolerance)
                }
            }
            // HDR highlights must not stay white halfway through the fade.
            precondition(abs(frames[7][4] - frames[7][9]) < 22 && frames[7][4] < 160)
            precondition(frames[8].max()! < 30)
        }
        var preview: [[Int]] = []
        for time in times { preview.append(patches(try await renderer.preview(time))) }
        verify(preview, tolerance: 3)
        let dest = dir.appendingPathComponent(curve + "-output.mp4")
        try await Movie.write(p, to: dest, width: 640) { _ in }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: dest))
        generator.requestedTimeToleranceBefore = secondsTime(0.02)
        generator.requestedTimeToleranceAfter = secondsTime(0.02)
        var exported: [[Int]] = []
        for time in times { exported.append(patches(try await generator.image(at: secondsTime(time)).image)) }
        verify(exported, tolerance: 6)
        print("Passed mixed photo/video exposure, dissolve and fade checks:", curve)
    }
}
