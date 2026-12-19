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
    static func isAudio(_ url: URL) -> Bool {
        ["mp3", "m4a", "aac", "wav", "aiff", "aif", "flac", "caf"].contains(url.pathExtension.lowercased())
            || UTType(filenameExtension: url.pathExtension)?.conforms(to: .audio) == true
    }
    static func isVisual(_ url: URL) -> Bool {
        images.contains(url.pathExtension.lowercased()) || isMovie(url)
            || UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true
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
                    guard isVisual(file),
                          (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
                    files.append(file)
                }
                result += files.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
            } else { result.append(url) }
        }
        return result
    }

    static func photoDate(_ props: [CFString: Any]) -> Date? {
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any]
        let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        guard let value = (exif?[kCGImagePropertyExifDateTimeOriginal] ??
                           exif?[kCGImagePropertyExifDateTimeDigitized] ??
                           tiff?[kCGImagePropertyTIFFDateTime]) as? String else { return nil }
        let offset = exif?["OffsetTimeOriginal" as CFString] as? String ?? ""
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy:MM:dd HH:mm:ss" + (offset.isEmpty ? "" : "XXXXX")
        return parser.date(from: value + offset)
    }

    static func clip(_ url: URL) async throws -> Clip {
        let values = try? url.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
        let fallback = values?.creationDate ?? values?.contentModificationDate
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
            let item = try? await asset.load(.creationDate)
            let captured = try? await item?.load(.dateValue)
            return Clip(url: url, aspect: abs(display.width / display.height), duration: duration, captured: captured ?? fallback)
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Double,
              let h = props[kCGImagePropertyPixelHeight] as? Double, w > 0, h > 0 else {
            throw Problem(url.lastPathComponent)
        }
        let rotated = (props[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
        return Clip(url: url, aspect: rotated ? h / w : w / h, captured: photoDate(props) ?? fallback)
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
            throw Problem(L("Bild kann nicht gelesen werden – %@", url.lastPathComponent))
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
