import Foundation
import AVFoundation
import ImageIO

@main
struct Check {
    static func checkPhotoStack(_ clips: [Clip]) throws {
        var p = Project()
        p.settings.style = .stack
        // Interleave all four sizes, using identical media for each group size.
        for i in 0..<400 {
            let count = i % 4 + 1
            let id = UUID(uuidString: String(format: "00000000-0000-4000-8000-%012x", i))!
            var slide = Slide(id: id, clips: Array(clips.prefix(count)))
            slide.layout = (i / 4) % slide.options.count
            p.slides.append(slide)
        }
        let plan = SlidePresentation(p)
        let copy = try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(p))
        let restored = SlidePresentation(copy)
        var runs = [Int: Int]()
        var previous = [Int: Placement]()
        for (i, slide) in p.slides.enumerated() {
            let count = slide.clips.count
            let tiles = plan.placements(for: slide)
            precondition(tiles == restored.placements(for: copy.slides[i]))
            let lead = tiles[0]
            let sign = lead.degrees > 0 ? 1 : -1
            let run = runs[count, default: 0]
            runs[count] = run.signum() == sign ? run + sign : sign
            precondition(abs(runs[count]!) <= 2)
            if let last = previous[count] {
                precondition(lead.degrees != last.degrees && lead.card.origin != last.card.origin)
            }
            previous[count] = lead
            for tile in tiles {
                let box = tile.card
                let transform = CGAffineTransform(translationX: box.midX, y: box.midY)
                    .rotated(by: tile.degrees * .pi / 180).translatedBy(x: -box.midX, y: -box.midY)
                precondition(Layout.canvas.contains(box.applying(transform)))
                precondition(box.contains(tile.photo) && !tile.photo.isEmpty)
            }
        }
        print("Photo Stack variation, tilt runs, safe edges and reload OK")
    }

    static func main() async throws {
        setbuf(stdout, nil)
        let folder = URL(fileURLWithPath: ".build/fixtures", isDirectory: true).absoluteURL
        let files = Media.files([folder])
        var clips: [Clip] = []
        for url in files {
            clips.append(try await Media.clip(url))
        }
        precondition(clips.count == 1000, "Files \(files.count) \(files.suffix(4))")
        try checkPhotoStack(clips)
        let exif: [CFString: Any] = [kCGImagePropertyExifDictionary: [
            kCGImagePropertyExifDateTimeOriginal: "2020:03:04 15:10:11",
            "OffsetTimeOriginal" as CFString: "+02:00"
        ]]
        let date = Media.photoDate(exif)
        precondition(date == ISO8601DateFormatter().date(from: "2020-03-04T13:10:11Z"))
        var oldest = clips[1], newest = clips[0]
        oldest.captured = date
        newest.captured = Date(timeIntervalSince1970: 1700000000)
        precondition(MediaOrder.oldest.sorted([newest, oldest]) == [oldest, newest])
        precondition(MediaOrder.newest.sorted([oldest, newest]) == [newest, oldest])
        precondition(MediaOrder.name.sorted([oldest, newest]) == [newest, oldest])
        precondition(MediaOrder.reverseName.sorted([newest, oldest]) == [oldest, newest])
        var repeated = clips[5]
        repeated.captured = date
        var months = Project(slides: [Slide(clips: [oldest]), Slide(clips: [repeated]), Slide(clips: [newest])])
        precondition(months.monthLabels().isEmpty)
        months.showMonths = true
        months.setIntro(Intro())
        precondition(months.monthLabels(locale: Locale(identifier: "en"))[1] == ["March 2020"])
        precondition(months.monthLabels(locale: Locale(identifier: "de")) == [1: ["März 2020"], 3: ["November 2023"]])
        precondition(months.move(newest.id, into: months.slides[2].id) == 2)
        precondition(months.monthLabels()[2] == ["November 2023"])
        var manual = Project(slides: [
            Slide(clips: Array(clips[0..<3]), layout: 4),
            Slide(clips: Array(clips[3..<6]), layout: 4)
        ])
        func best(_ slide: Slide) -> Bool {
            let options = slide.options
            return options[slide.layout].loss == options.map(\.loss).min()
        }
        manual.swap(clips[0].id, clips[3].id)
        precondition(manual.slides.allSatisfy(best))
        precondition(manual.move(clips[1].id, into: manual.slides[1].id) == 1)
        precondition(manual.slides.allSatisfy(best))
        manual.remove(clips[4].id)
        precondition(manual.slides.allSatisfy(best))
        var split = Project(slides: [Slide(clips: Array(clips[0..<3])), Slide(clips: [clips[4]])])
        split.setIntro(Intro())
        let oldSlide = split.slides[2]
        let video = clips.first(where: { $0.video })!
        split.slides[1].clips.append(video)
        let beforeSplit = split
        precondition(split.insertSlide(for: .clip(video.id), at: 0) == nil)
        precondition(split.insertSlide(for: .clip(video.id), at: 4) == nil)
        precondition(split.insertSlide(for: .clip(clips[4].id), at: 2) == nil)
        precondition(split == beforeSplit)
        precondition(split.insertSlide(for: .clip(video.id), at: 2) == 2)
        precondition(split.slides[2].clips == [video] && split.slides[3] == oldSlide)
        precondition(best(split.slides[1]) && split.intro != nil)
        precondition(split.insertSlide(for: .clip(video.id), at: 1) == 1)
        precondition(split.slides[1].clips == [video] && split.media.count == beforeSplit.media.count)
        precondition(Set(split.media.map(\.id)) == Set(beforeSplit.media.map(\.id)))
        // Preserve the full collage, including its identity, custom layout and video trim.
        split = beforeSplit
        split.slides[1].layout = 2
        split.slides[1].clips[3].start = 0.3
        split.slides[1].clips[3].length = 0.5
        let collage = split.slides[1]
        let source = SwapItem.slide(collage.id)
        let beforeMove = split
        for gap in [-1, 0, 1, 2, 4] {
            precondition(split.insertSlide(for: source, at: gap) == nil)
        }
        precondition(split.insertSlide(for: .slide(split.slides[0].id), at: 3) == nil)
        precondition(split == beforeMove)
        precondition(split.insertSlide(for: source, at: 3) == 2)
        precondition(split.slides == [beforeMove.slides[0], oldSlide, collage])
        precondition(split.insertSlide(for: source, at: 1) == 1)
        precondition(split.slides == beforeMove.slides && split.order == .manual)

        var project = Project()
        precondition(project.order == .oldest)
        project.arrange(clips)
        precondition(project.media == clips)
        precondition(Set(project.slides.map { $0.clips.count }) == [1, 2, 3, 4])
        print("1000 files:", project.slides.count, "slides", Set(project.slides.map { $0.clips.count }))
        for slide in project.slides {
            let rects = slide.frames
            precondition(abs(rects.reduce(0) { $0 + $1.width * $1.height } - 144) < 0.0001)
            for (i, a) in rects.enumerated() {
                for b in rects.dropFirst(i + 1) {
                    let overlap = a.intersection(b)
                    precondition(overlap.width * overlap.height < 0.0001)
                }
            }
        }
        for n in 1...4 {
            project.settings.minimum = n
            project.settings.maximum = n
            project.arrange(clips)
            precondition(project.slides.dropLast().allSatisfy { $0.clips.count == n })
        }
        project.swap(clips[0].id, clips[1].id)
        project.swap(clips[1].id, clips[5].id)
        precondition(project.media[0] == clips[5])
        project.remove(clips[0].id)
        precondition(project.media.count == 999)
        let last = project.slides.last!
        project.swap(project.slides.first!.id, last.id)
        precondition(project.slides.first == last)
        var movie = clips.first(where: { $0.video })!
        movie.start = 0.5
        movie.length = 1.0
        project = Project()
        project.settings.still = 1.5
        project.settings.dissolve = 0.3
        project.slides = [Slide(clips: Array(clips.prefix(3))), Slide(clips: [movie]), Slide(clips: [clips[4]])]
        let url = folder.deletingLastPathComponent().appendingPathComponent("film.bettermemory")
        for file in ["a.wav","b.m4a"] {
            project.music.append(try await Media.song(folder.appendingPathComponent(file)))
        }
        try JSONEncoder().encode(project).write(to: url)
        let loaded = try Project.read(url)
        precondition(project == loaded)
        let timeline = Timeline(project)
        // The last photo needs 0.3 s of dissolve, 1.5 s of fade and 0.4 s of music.
        precondition(abs(timeline.duration - 4.1) < 0.0001)
        let r = Renderer(project, width: 640)
        for t in [0.0, 1.5, 2.0, 1.8, 3.2] { print("Preview",t); _ = try await r.preview(t) }
        for width in [1920,3840] {
            let out = folder.deletingLastPathComponent().appendingPathComponent("film-\(width).mp4")
            try await Movie.write(project, to: out, width: width) { _ in }
            let asset = AVURLAsset(url: out)
            let duration = try await asset.load(.duration)
            let video = try await asset.loadTracks(withMediaType: .video).first!
            let size = try await video.load(.naturalSize)
            let music = try await asset.loadTracks(withMediaType: .audio)
            precondition(music.count == 1 && abs(duration.seconds - timeline.duration) < 0.04)
            precondition(size.width == Double(width))
            print("Passed:", width, duration.seconds)
        }
        let silent = folder.deletingLastPathComponent().appendingPathComponent("portrait.mp4")
        let portrait = Project(settings: Settings(still: 0.5), slides: [Slide(clips: [clips[0]])])
        try await Movie.write(portrait, to: silent, width: 1920) { _ in }
        let silentTracks = try await AVURLAsset(url: silent).loadTracks(withMediaType: .audio)
        precondition(silentTracks.isEmpty)
        let before = try Data(contentsOf: silent)
        var broken = portrait
        broken.slides[0].clips[0].url = folder.appendingPathComponent("missing.jpg")
        do {
            try await Movie.write(broken, to: silent, width: 1920) { _ in }
            fatalError("Missing source was accepted")
        } catch is Problem {}
        let after = try Data(contentsOf: silent)
        precondition(before == after)
        print("Passed silent export and failed overwrite checks")

        let dir = folder.deletingLastPathComponent()
        try await checkColor(in: dir)
        var clip = try await Media.clip(dir.appendingPathComponent("tone.mp4"))
        clip.start = 0.4
        clip.length = 1.8
        var song = try await Media.song(dir.appendingPathComponent("bed.wav"))
        song.trimStart = 0.3
        song.trimEnd = 0.3
        precondition(abs(song.playable - 1) < 0.001)
        var mix = Project(settings: Settings(still: 1, dissolve: 0),
                          slides: [Slide(clips: [clip]), Slide(clips: [clips[1]])], music: [song])
        // Isolate the existing video ducking and trim checks from playlist crossfades.
        mix.settings.transitions = FadeSettings(crossfade: 0, picture: 0.65, tail: 0.3)
        mix.showMonths = true
        mix.setIntro(Intro(text: "Unsere\nErinnerungen", photo: false, duration: 1))
        mix.arrange(mix.media)
        precondition(mix.slides.count == 3 && mix.intro != nil)
        let saved = dir.appendingPathComponent("mixed.bettermemory")
        try JSONEncoder().encode(mix).write(to: saved)
        let roundTrip = try Project.read(saved)
        precondition(roundTrip == mix)
        for variant in ["mix", "solo"] {
            if variant == "solo" { mix.music = [] }
            try await Movie.write(mix, to: dir.appendingPathComponent(variant + ".mp4"), width: 640) { _ in }
        }
        var first = try await Media.song(dir.appendingPathComponent("first.wav"))
        first.trimStart = 0.2
        first.trimEnd = 0.3
        let second = try await Media.song(dir.appendingPathComponent("second.m4a"))
        var ending = Project(settings: Settings(still: 8.3, zoom: 0),
                             slides: [Slide(clips: [clips[1]])], music: [first, second])
        ending.settings.transitions = FadeSettings(crossfade: 1.2, picture: 1.1, tail: 0.3)
        let fade = Timeline(ending).ending
        precondition(fade.brightness(remaining: 1.5) == 1 && fade.brightness(remaining: 0.2) == 0)
        precondition(abs(fade.brightness(remaining: 0.85) - 0.5) < 0.001)
        try await Movie.write(ending, to: dir.appendingPathComponent("fades.mp4"), width: 640) { _ in }
        var finalVideo = ending
        finalVideo.slides = [Slide(clips: [clip])]
        finalVideo.settings.transitions = FadeSettings(crossfade: 0, picture: 0.6, tail: 0.3)
        try await Movie.write(finalVideo, to: dir.appendingPathComponent("finalVideo.mp4"), width: 640) { _ in }
        finalVideo.settings.transitions = FadeSettings(picture: 8, tail: 2)
        let limited = Timeline(finalVideo)
        precondition(limited.duration == clip.length && abs(limited.ending.total - limited.duration) < 0.0001)

        var extended = ending
        extended.settings.still = 5
        extended.slides.insert(Slide(clips: [clips[2]]), at: 0)
        let original = Timeline(extended)
        extended.settings.transitions = FadeSettings(crossfade: 1.2, picture: 8, tail: 2)
        let longer = Timeline(extended)
        precondition(longer.entries[1].start == original.entries[1].start)
        precondition(longer.entries[1].overlap == 0.8 && longer.entries[1].duration == 10.8)
        precondition(longer.duration == 15 && longer.ending.picture == 8 && longer.ending.tail == 2)
        try await Movie.write(extended, to: dir.appendingPathComponent("extended.mp4"), width: 640) { _ in }
        extended.music = []
        precondition(Timeline(extended).ending.tail == 0 && Timeline(extended).duration == 13)
        extended.settings.transitions.picture = 0
        precondition(Timeline(extended).duration == original.duration)
        ending.settings.still = 0.5
        let short = Timeline(ending)
        precondition(short.ending.total <= short.duration)
        ending.settings.transitions.picture = 0
        precondition(Timeline(ending).ending.brightness(remaining: 0) == 1)
    }
}
