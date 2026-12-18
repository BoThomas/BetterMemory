import AVFoundation
import ImageIO
import UniformTypeIdentifiers

func secondsTime(_ seconds: Double) -> CMTime {
    CMTime(seconds: seconds, preferredTimescale: 60000)
}

enum Media {
    static let movies: Set<String> = ["mov", "mp4", "m4v", "mpg", "mpeg", "avi", "3gp"]
    static let images: Set<String> = ["jpg", "jpeg", "heic", "heif", "png", "webp", "tiff", "tif", "bmp", "gif", "avif", "dng"]
    static func isMovie(_ url: URL) -> Bool {
        movies.contains(url.pathExtension.lowercased()) || UTType(filenameExtension: url.pathExtension)?.conforms(to: .movie) == true
    }
    static func files(_ roots: [URL]) -> [URL] {
        let fm = FileManager.default
        var result: [URL] = []
        for url in roots {
            if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                guard let walker = fm.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey],
                                                options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
                var files: [URL] = []
                for case let file as URL in walker {
                    guard images.contains(file.pathExtension.lowercased()) || isMovie(file) ||
                          UTType(filenameExtension: file.pathExtension)?.conforms(to: .image) == true,
                          (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
                    files.append(file)
                }
                result += files.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
            } else { result.append(url) }
        }
        return result
    }

    static func clip(_ url: URL) async throws -> Clip {
        if isMovie(url) {
            let asset = AVURLAsset(url: url)
            guard let track = try await asset.loadTracks(withMediaType: .video).first else {
                throw Problem(url.lastPathComponent)
            }
            let (size, transform, range) = try await track.load(.naturalSize, .preferredTransform, .timeRange)
            let display = size.applying(transform)
            let duration = range.duration.seconds
            guard duration.isFinite, duration > 0, display.height != 0, display.width != 0 else {
                throw Problem(url.lastPathComponent)
            }
            return Clip(url: url, aspect: abs(display.width / display.height), duration: duration)
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Double,
              let h = props[kCGImagePropertyPixelHeight] as? Double, w > 0, h > 0 else {
            throw Problem(url.lastPathComponent)
        }
        let rotated = (props[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
        return Clip(url: url, aspect: rotated ? h / w : w / h)
    }

    static func song(_ url: URL) async throws -> Song {
        guard let track = try await AVURLAsset(url: url).loadTracks(withMediaType: .audio).first else {
            throw Problem(url.lastPathComponent)
        }
        let duration = try await track.load(.timeRange).duration.seconds
        guard duration.isFinite, duration >= 0.1 else { throw Problem(url.lastPathComponent) }
        return Song(url: url, duration: duration)
    }

    static func photo(_ url: URL, pixels: Int) throws -> CGImage {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw Problem("Bild kann nicht gelesen werden – \(url.lastPathComponent)")
        }
        return image
    }

    static func thumbnail(_ clip: Clip, size: Int) async throws -> CGImage {
        if !clip.video { return try photo(clip.url, pixels: size) }
        let gen = AVAssetImageGenerator(asset: AVURLAsset(url: clip.url))
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: size, height: size)
        gen.requestedTimeToleranceAfter = secondsTime(0.06)
        gen.requestedTimeToleranceBefore = secondsTime(0.06)
        return try await gen.image(at: secondsTime(clip.start)).image
    }
}

// One composition shared by the preview player and the export audio reader.
func soundtrack(_ project: Project, duration: Double) async throws -> (AVComposition, AVAudioMix)? {
    guard !project.music.isEmpty, duration > 0 else { return nil }
    let composition = AVMutableComposition()
    guard let target = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
    else { throw Problem("Tonspur konnte nicht angelegt werden.") }
    var cursor = CMTime.zero
    let end = secondsTime(duration)
    var sources: [(AVAsset, AVAssetTrack, CMTimeRange)] = []
    for song in project.music {
        try Task.checkCancellation()
        let asset = AVURLAsset(url: song.url)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else {
            throw Problem("Musik fehlt – \(song.url.lastPathComponent)")
        }
        let range = try await track.load(.timeRange)
        guard range.duration.seconds >= 0.1 else { throw Problem(song.url.lastPathComponent) }
        sources.append((asset, track, range))
        if CMTimeAdd(cursor, range.duration) >= end { break }
        cursor = cursor + range.duration
    }
    cursor = .zero
    var i = 0
    while cursor < end {
        try Task.checkCancellation()
        let (_, source, range) = sources[i % sources.count]
        let length = min(end - cursor, range.duration)
        try target.insertTimeRange(CMTimeRange(start: range.start, duration: length), of: source, at: cursor)
        cursor = cursor + length
        i += 1
    }
    let mix = AVMutableAudioMix()
    let parameters = AVMutableAudioMixInputParameters(track: target)
    parameters.setVolumeRamp(fromStartVolume: 1, toEndVolume: 0,
        timeRange: CMTimeRange(start: secondsTime(max(duration * 0.75, duration - 2)), end: end))
    mix.inputParameters = [parameters]
    return (composition, mix)
}
