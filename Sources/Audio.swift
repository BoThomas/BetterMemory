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
    guard reader.startReading() else { throw reader.error ?? Problem(L("Videoton konnte nicht gelesen werden.")) }
    let file = try destination.map { try AVAudioFile(forWriting: $0, settings: format.settings,
                                                     commonFormat: .pcmFormatFloat32, interleaved: true) }
    var level = Level()
    while let sample = output.copyNextSampleBuffer() {
        try Task.checkCancellation()
        let frames = sample.numSamples
        guard frames > 0 else { continue }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
              let samples = buffer.floatChannelData?[0] else { throw Problem(L("Tonpuffer fehlt.")) }
        buffer.frameLength = AVAudioFrameCount(frames)
        let status = CMSampleBufferCopyPCMDataIntoAudioBufferList(sample, at: 0, frameCount: Int32(frames),
                                                                  into: buffer.mutableAudioBufferList)
        guard status == noErr else { throw Problem(L("Fehler beim Lesen der Audiodaten (%d).", status)) }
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
    if reader.status == .failed { throw reader.error ?? Problem(L("Fehler beim Lesen des Videotons.")) }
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
    guard let track = try await louder.loadTracks(withMediaType: .audio).first else { throw Problem(L("Tonspur fehlt.")) }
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
                else { throw Problem(L("Videoton kann nicht hinzugefügt werden.")) }
                let params = AVMutableAudioMixInputParameters(track: track)
                if segment.at > .zero { params.setVolume(0, at: .zero) }
                lanes.append((track, params, .zero))
            }
            let (track, params, _) = lanes[lane]
            try track.insertTimeRange(segment.range, of: segment.track, at: segment.at)
            lanes[lane].2 = segment.end
            // Only the music should remain over the final black frames.
            let audibleEnd = min(segment.end, secondsTime(timeline.duration - timeline.ending.tail))
            guard audibleEnd > segment.at else {
                params.setVolume(0, at: segment.at)
                continue
            }
            let fade = secondsTime(min(0.45, (audibleEnd - segment.at).seconds * 0.4))
            let gain = segment.gain / Float(segments.count)
            let fadeStart = max(segment.at + fade, min(audibleEnd - fade,
                                secondsTime(timeline.duration - timeline.ending.total)))
            params.setVolumeRamp(fromStartVolume: 0, toEndVolume: gain,
                                 timeRange: CMTimeRange(start: segment.at, duration: fade))
            params.setVolumeRamp(fromStartVolume: gain, toEndVolume: 0,
                                 timeRange: CMTimeRange(start: fadeStart, end: audibleEnd))
            windows.append(CMTimeRange(start: segment.at, duration: segment.range.duration))
        }
    }
    return (lanes.map { $0.1 }, windows)
}

private struct MusicPoint {
    let time: Double
    let gain: Double
}

private func musicEnvelope(windows: [CMTimeRange], duration: Double, duck: Double, finalFade: Double) -> [MusicPoint] {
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
    var envelope = [MusicPoint(time: 0, gain: 1)]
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
        for t in times.dropFirst() {
            let videoGain = a.1 + (b.1 - a.1) * (t - a.0) / (b.0 - a.0)
            let endGain = finalFade > 0 ? min(1, max(0, (duration - t) / finalFade)) : 1
            envelope.append(MusicPoint(time: t, gain: videoGain * endGain))
        }
    }
    return envelope
}

// AVAudioMix ramps on one track must not overlap. Multiply the crossfade by
// the music envelope (ducking and film ending) before sending ramps to AVFoundation.
private struct MusicRegion {
    let parameters: AVMutableAudioMixInputParameters
    let start: Double
    let end: Double
    let fadeIn: Double

    func apply(envelope: [MusicPoint], fadeOut: Double) {
        let inEnd = start + fadeIn
        let outStart = end - fadeOut
        func crossfade(_ time: Double) -> Double {
            if time < inEnd, fadeIn > 0 {
                return sin(max(0, (time - start) / fadeIn) * .pi / 2)
            }
            if time > outStart, fadeOut > 0 {
                return sin(max(0, (end - time) / fadeOut) * .pi / 2)
            }
            return 1
        }
        for (a, b) in zip(envelope, envelope.dropFirst()) {
            if a.time >= end { break }
            let left = max(a.time, start), right = min(b.time, end)
            guard right > left else { continue }
            func gain(_ t: Double) -> Float {
                let fraction = (t - a.time) / (b.time - a.time)
                return Float((a.gain + (b.gain - a.gain) * fraction) * crossfade(t))
            }
            // Approximate a constant-power transition, with no extra ramps on the plateau.
            let boundaries = [left, inEnd, outStart, right].filter { $0 >= left && $0 <= right }
            for (x, y) in zip(boundaries, boundaries.dropFirst()) where y > x {
                let steps = y <= inEnd || x >= outStart ? 16 : 1
                var time = x
                for step in 1...steps {
                    let next = step == steps ? y : x + (y - x) * Double(step) / Double(steps)
                    if secondsTime(next) > secondsTime(time) {
                        parameters.setVolumeRamp(fromStartVolume: gain(time), toEndVolume: gain(next),
                            timeRange: CMTimeRange(start: secondsTime(time), end: secondsTime(next)))
                    }
                    time = next
                }
            }
        }
    }
}

private struct MusicSource {
    let asset: AVURLAsset
    let track: AVAssetTrack
    let range: CMTimeRange

    init(_ song: Song) async throws {
        let asset = AVURLAsset(url: song.url)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else {
            throw Problem(L("Musik fehlt – %@", song.url.lastPathComponent))
        }
        let full = try await track.load(.timeRange)
        range = CMTimeRange(start: full.start + secondsTime(song.trimStart ?? 0),
                            end: full.end - secondsTime(song.trimEnd ?? 0))
        guard range.duration.seconds >= 0.0999 else { throw Problem(song.url.lastPathComponent) }
        self.asset = asset
        self.track = track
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
    let transitions = project.settings.transitions
    let ending = Timeline(project).ending
    let envelope = musicEnvelope(windows: windows, duration: duration, duck: project.duck ?? 0.25,
                                 finalFade: ending.total)
    var lanes: [(AVMutableCompositionTrack, AVMutableAudioMixInputParameters)] = []
    var sources: [MusicSource] = []
    var cursor = CMTime.zero
    var previous: MusicRegion?
    var i = 0
    while cursor < end {
        try Task.checkCancellation()
        let songIndex = i % project.music.count
        if songIndex == sources.count {
            sources.append(try await MusicSource(project.music[songIndex]))
        }
        let source = sources[songIndex]
        // Keep both fades within the trimmed song, even for very short looped tracks.
        let priorLength = previous.map { $0.end - $0.start } ?? 0
        let overlap = min(transitions.crossfade, priorLength / 2, source.range.duration.seconds / 2)
        let fade = CMTime(value: Int64(overlap * 60000), timescale: 60000)
        let start = cursor - fade
        let length = min(end - start, source.range.duration)
        let lane = transitions.crossfade > 0 ? i % 2 : 0
        if lane == lanes.count {
            guard let track = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
            else { throw Problem(L("Tonspur konnte nicht angelegt werden.")) }
            let parameters = AVMutableAudioMixInputParameters(track: track)
            // A decode buffer may straddle the start of the first fade-in.
            if start > .zero { parameters.setVolume(0, at: .zero) }
            lanes.append((track, parameters))
        }
        let (track, parameters) = lanes[lane]
        try track.insertTimeRange(CMTimeRange(start: source.range.start, duration: length),
                                  of: source.track, at: start)
        previous?.apply(envelope: envelope, fadeOut: fade.seconds)
        cursor = start + length
        previous = MusicRegion(parameters: parameters, start: start.seconds, end: cursor.seconds,
                               fadeIn: fade.seconds)
        i += 1
    }
    previous?.apply(envelope: envelope, fadeOut: 0)
    sound.mix.inputParameters = params + lanes.map { $0.1 }
    return sound
}
