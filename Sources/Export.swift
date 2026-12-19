import AVFoundation
import CoreImage

enum Movie {
    static let fps: Int32 = 30

    static func write(_ p: Project, to url: URL, width: Int,
                      progress: @escaping (Double) -> Void) async throws {
        guard !p.slides.isEmpty else { throw Problem(L("Es gibt noch keine Slides.")) }
        let renderer = Renderer(p, width: width)
        let duration = renderer.timeline.duration
        let count = max(1, Int(ceil(duration * Double(fps) - 0.0000001)))
        let temp = url.deletingLastPathComponent().appendingPathComponent(".\(UUID()).mp4")
        let writer = try AVAssetWriter(outputURL: temp, fileType: .mp4)
        defer {
            if writer.status == .writing { writer.cancelWriting() }
            try? FileManager.default.removeItem(at: temp)
        }
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2
            ],
            AVVideoWidthKey: width, AVVideoHeightKey: width * 9 / 16,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: width >= 3840 ? 42_000_000 : 12_000_000,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                AVVideoExpectedSourceFrameRateKey: fps
            ]
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: width * 9 / 16,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]
        ])
        guard writer.canAdd(video) else { throw Problem(L("H.264 wird nicht unterstützt.")) }
        writer.add(video)
        var audio: AVAssetWriterInput?
        var reader: AVAssetReader?
        var output: AVAssetReaderAudioMixOutput?
        let audioPlan = try await soundtrack(p, duration: duration)
        defer { withExtendedLifetime(audioPlan) {} }
        if let audioPlan {
            let composition = audioPlan.composition
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100,
                AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 192000
            ])
            let source = try AVAssetReader(asset: composition)
            let tracks = try await composition.loadTracks(withMediaType: .audio)
            let pcm = AVAssetReaderAudioMixOutput(audioTracks: tracks, audioSettings: [
                AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 2
            ])
            pcm.audioMix = audioPlan.mix
            guard writer.canAdd(input), source.canAdd(pcm) else { throw Problem(L("Audioformat nicht unterstützt.")) }
            writer.add(input)
            source.add(pcm)
            guard source.startReading() else { throw source.error ?? Problem(L("Musik kann nicht gelesen werden.")) }
            reader = source
            audio = input
            output = pcm
        }
        guard writer.startWriting() else { throw writer.error ?? Problem(L("MP4 kann nicht geschrieben werden.")) }
        writer.startSession(atSourceTime: .zero)
        guard let pool = adaptor.pixelBufferPool else { throw Problem(L("Videopuffer fehlt.")) }

        var index = 0
        var soundTime = 0.0
        while index < count || audio != nil {
            try Task.checkCancellation()
            guard writer.status == .writing else { throw writer.error ?? Problem(L("Export abgebrochen.")) }
            var advanced = false
            if let input = audio, input.isReadyForMoreMediaData,
               soundTime <= Double(index) / Double(fps) + 0.3 || index == count || !video.isReadyForMoreMediaData {
                if let sample = output?.copyNextSampleBuffer() {
                    guard input.append(sample) else { throw writer.error ?? Problem(L("Tonspur kann nicht geschrieben werden.")) }
                    soundTime = sample.presentationTimeStamp.seconds
                } else {
                    if reader?.status == .failed { throw reader?.error ?? Problem(L("Musik kann nicht gelesen werden.")) }
                    input.markAsFinished()
                    audio = nil
                }
                advanced = true
            }
            if index < count && video.isReadyForMoreMediaData {
                let pts = CMTime(value: Int64(index), timescale: fps)
                let frame = try await renderer.frame(pts.seconds)
                try autoreleasepool {
                    var buffer: CVPixelBuffer?
                    guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess, let buffer
                    else { throw Problem(L("Nicht genügend Speicher für den Export.")) }
                    renderer.context.render(frame, to: buffer, bounds: renderer.bounds, colorSpace: renderer.color)
                    guard adaptor.append(buffer, withPresentationTime: pts)
                    else { throw writer.error ?? Problem(L("Videobild kann nicht gespeichert werden.")) }
                }
                index += 1
                if index == count { video.markAsFinished() }
                if index % 6 == 0 { progress(Double(index) / Double(count)) }
                advanced = true
            }
            if !advanced { try await Task.sleep(nanoseconds: 2_000_000) }
        }
        writer.endSession(atSourceTime: CMTime(value: Int64(count), timescale: fps))
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? Problem(L("Export fehlgeschlagen.")) }
        try Task.checkCancellation()
        if FileManager.default.fileExists(atPath: url.path) {
            _ = try FileManager.default.replaceItemAt(url, withItemAt: temp)
        } else { try FileManager.default.moveItem(at: temp, to: url) }
        progress(1)
    }
}
