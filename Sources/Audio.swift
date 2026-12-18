import AVFoundation
import Accelerate

// Keep amplified segments local and only for the lifetime of this playback/export.
final class Soundtrack {
    let composition = AVMutableComposition()
    let mix = AVMutableAudioMix()
    private var files: [URL] = []
    func temporaryFile() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("BM-\(UUID()).caf")
        files.append(url)
        return url
    }
    deinit { for url in files { try? FileManager.default.removeItem(at: url) } }
}

private struct Level {
    var energy = 0.0
    var samples = 0
    var peak: Float = 0
    var rms: Float { Float(sqrt(energy / Double(max(1, samples)))) }
    // Aim for roughly -18 dBFS RMS, reserving peak headroom. Limit gain on noisy clips.
    var gain: Float { min(8, 0.125 / max(rms, 0.00001), 0.72 / max(peak, 0.00001)) }
}

private func readPCM(_ asset: AVAsset, _ track: AVAssetTrack, range: CMTimeRange,
                     gain: Float = 1, destination: URL? = nil) throws -> Level {
    let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 44100, channels: 2, interleaved: true)!
    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderAudioMixOutput(audioTracks: [track], audioSettings: format.settings)
    reader.add(output)
    reader.timeRange = range
    guard reader.startReading() else { throw reader.error ?? Problem("Videoton konnte nicht gelesen werden.") }
    let file = try destination.map { try AVAudioFile(forWriting: $0, settings: format.settings,
                                                     commonFormat: .pcmFormatFloat32, interleaved: true) }
    var level = Level()
    while let sample = output.copyNextSampleBuffer() {
        try Task.checkCancellation()
        let frames = sample.numSamples
        guard frames > 0 else { continue }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
              let samples = buffer.floatChannelData?[0] else { throw Problem("Tonpuffer fehlt.") }
        buffer.frameLength = AVAudioFrameCount(frames)
        let status = CMSampleBufferCopyPCMDataIntoAudioBufferList(sample, at: 0, frameCount: Int32(frames),
                                                                  into: buffer.mutableAudioBufferList)
        guard status == noErr else { throw Problem("Fehler beim Lesen der Audiodaten (\(status)).") }
        let count = vDSP_Length(frames * 2)
        if let file {
            var multiplier = gain
            vDSP_vsmul(samples, 1, &multiplier, samples, 1, count)
            try file.write(from: buffer)
        } else {
            var peak: Float = 0
            var sum: Float = 0
            vDSP_maxmgv(samples, 1, &peak, count)
            vDSP_svesq(samples, 1, &sum, count)
            level.energy += Double(sum)
            level.samples += frames * 2
            level.peak = max(peak, level.peak)
        }
    }
    if reader.status == .failed { throw reader.error ?? Problem("Fehler beim Lesen des Videotons.") }
    return level
}

private struct Segment {
    let asset: AVAsset
    let track: AVAssetTrack
    let range: CMTimeRange
    let at: CMTime
    let gain: Float
    var end: CMTime { at + range.duration }
}

private func videoSegment(_ clip: Clip, project: Project, start: Double, sound: Soundtrack) async throws -> Segment? {
    let asset = AVURLAsset(url: clip.url)
    guard let audio = try await asset.loadTracks(withMediaType: .audio).first,
          let video = try await asset.loadTracks(withMediaType: .video).first else { return nil }
    let offset = try await video.load(.timeRange).start + secondsTime(clip.start)
    let selected = CMTimeRange(start: offset, duration: secondsTime(clip.seconds(project.settings)))
    let range = try await audio.load(.timeRange).intersection(selected)
    guard range.duration.seconds > 0.002 else { return nil }
    let at = secondsTime(start) + (range.start - offset)
    let level = try readPCM(asset, audio, range: range)
    guard level.peak > 0.0001 else { return nil }
    let gain: Float = project.normalize == false ? 1 : level.gain
    if gain <= 1 {
        return Segment(asset: asset, track: audio, range: range, at: at, gain: gain)
    }
    // AVAudioMix volume ramps only attenuate. Boost quiet clips before the ramps.
    let url = sound.temporaryFile()
    _ = try readPCM(asset, audio, range: range, gain: gain, destination: url)
    let louder = AVURLAsset(url: url)
    guard let track = try await louder.loadTracks(withMediaType: .audio).first else { throw Problem("Tonspur fehlt.") }
    let available = try await track.load(.timeRange)
    return Segment(asset: louder, track: track, range: CMTimeRange(start: available.start,
        duration: min(range.duration, available.duration)), at: at, gain: 1)
}

private func videoTracks(_ project: Project, sound: Soundtrack) async throws -> ([AVAudioMixInputParameters], [CMTimeRange]) {
    guard project.videoAudio == true else { return ([], []) }
    let timeline = Timeline(project)
    var lanes: [(AVMutableCompositionTrack, AVMutableAudioMixInputParameters, CMTime)] = []
    var windows: [CMTimeRange] = []
    for (i, slide) in project.slides.enumerated() {
        var segments: [Segment] = []
        for clip in slide.clips where clip.video {
            try Task.checkCancellation()
            if let segment = try await videoSegment(clip, project: project, start: timeline.entries[i].start, sound: sound) {
                segments.append(segment)
            }
        }
        for segment in segments {
            let lane = lanes.firstIndex(where: { $0.2 <= segment.at }) ?? lanes.count
            if lane == lanes.count {
                guard let track = sound.composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
                else { throw Problem("Videoton kann nicht hinzugefügt werden.") }
                lanes.append((track, AVMutableAudioMixInputParameters(track: track), .zero))
            }
            let (track, params, _) = lanes[lane]
            try track.insertTimeRange(segment.range, of: segment.track, at: segment.at)
            lanes[lane].2 = segment.end
            let fade = secondsTime(min(0.45, segment.range.duration.seconds * 0.4))
            let gain = segment.gain / Float(segments.count)
            params.setVolumeRamp(fromStartVolume: 0, toEndVolume: gain,
                                 timeRange: CMTimeRange(start: segment.at, duration: fade))
            params.setVolumeRamp(fromStartVolume: gain, toEndVolume: 0,
                                 timeRange: CMTimeRange(start: segment.end - fade, duration: fade))
            windows.append(CMTimeRange(start: segment.at, duration: segment.range.duration))
        }
    }
    return (lanes.map { $0.1 }, windows)
}

private func musicEnvelope(_ params: AVMutableAudioMixInputParameters, windows: [CMTimeRange],
                           duration: Double, duck: Double) {
    // Merge overlapping video and fade intervals so two clips cannot undo each other's ducking.
    var spans: [(Double, Double)] = []
    for window in windows.sorted(by: { $0.start < $1.start }) {
        let start = window.start.seconds, end = window.end.seconds
        if let last = spans.last, start - last.1 <= 0.8 {
            spans[spans.count-1].1 = max(last.1, end)
        } else { spans.append((start, end)) }
    }
    var points = [(0.0, 1.0)]
    for (start, end) in spans {
        let fade = min(0.4, (end - start) * 0.4)
        points += [(start, 1), (start + fade, duck), (end - fade, duck), (end, 1)]
    }
    points.append((duration, 1))
    let finalFade = min(2, duration * 0.25)
    let fadeStart = duration - finalFade
    for (a, b) in zip(points, points.dropFirst()) where b.0 > a.0 {
        var times = [a.0]
        if b.0 > fadeStart {
            if a.0 < fadeStart { times.append(fadeStart) }
            if a.1 != b.1 {
                let t = max(a.0, fadeStart)
                for k in 1..<8 { times.append(t + (b.0 - t) * Double(k) / 8) }
            }
        }
        times.append(b.0)
        func level(_ t: Double) -> Float {
            Float((a.1 + (b.1 - a.1) * (t - a.0) / (b.0 - a.0)) * min(1, max(0, (duration - t) / finalFade)))
        }
        for (x,y) in zip(times, times.dropFirst()) where secondsTime(y) > secondsTime(x) {
            params.setVolumeRamp(fromStartVolume: level(x), toEndVolume: level(y),
                                 timeRange: CMTimeRange(start: secondsTime(x), end: secondsTime(y)))
        }
    }
}

func soundtrack(_ project: Project, duration: Double) async throws -> Soundtrack? {
    guard project.hasSound, duration > 0 else { return nil }
    let sound = Soundtrack()
    let (params, windows) = try await videoTracks(project, sound: sound)
    sound.mix.inputParameters = params
    let composition = sound.composition
    let end = secondsTime(duration)
    if project.music.isEmpty {
        guard !params.isEmpty else { return nil }
        if composition.duration < end {
            composition.insertEmptyTimeRange(CMTimeRange(start: composition.duration, end: end))
        }
        return sound
    }
    guard let target = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
    else { throw Problem("Tonspur konnte nicht angelegt werden.") }
    var cursor = CMTime.zero
    var sources: [(AVAsset, AVAssetTrack, CMTimeRange)] = []
    for song in project.music {
        try Task.checkCancellation()
        let asset = AVURLAsset(url: song.url)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else {
            throw Problem("Musik fehlt – \(song.url.lastPathComponent)")
        }
        let full = try await track.load(.timeRange)
        let range = CMTimeRange(start: full.start + secondsTime(song.trimStart ?? 0),
                                end: full.end - secondsTime(song.trimEnd ?? 0))
        guard range.duration.seconds >= 0.0999 else { throw Problem(song.url.lastPathComponent) }
        sources.append((asset, track, range))
        cursor = cursor + range.duration
        if cursor >= end { break }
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
    let parameters = AVMutableAudioMixInputParameters(track: target)
    musicEnvelope(parameters, windows: windows, duration: duration, duck: project.duck ?? 0.25)
    sound.mix.inputParameters = params + [parameters]
    return sound
}
