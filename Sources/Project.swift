import Foundation
import CoreGraphics

// Use the app language for text rendered into exported videos as well as native controls.
let appLocale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "de")

func L(_ key: String, _ arguments: CVarArg...) -> String {
    let text = Bundle.main.localizedString(forKey: key, value: nil, table: nil)
    return arguments.isEmpty ? text : String(format: text, locale: appLocale, arguments: arguments)
}

struct Problem: LocalizedError {
    var errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

struct Clip: Codable, Identifiable, Equatable {
    var id = UUID()
    var url: URL
    var aspect: Double
    var duration: Double? = nil
    var start = 0.0
    var length: Double? = nil
    var captured: Date?
    var video: Bool { duration != nil }
    func seconds(_ settings: Settings) -> Double {
        guard let duration else { return settings.still }
        return min(duration - start, length ?? settings.video)
    }
}

struct LibraryTrack: Decodable, Identifiable {
    let id, mood, artist, title: String
    let duration: Double
    let source, license: URL
    static let directory = (Bundle.main.resourceURL ?? Bundle.main.bundleURL).appending(path: "Music")
    static let all: [LibraryTrack] = {
        guard let data = try? Data(contentsOf: directory.appending(path: "catalog.json")) else { return [] }
        return (try? JSONDecoder().decode([LibraryTrack].self, from: data)) ?? []
    }()
    var name: String { L(mood) }
    var url: URL { Self.directory.appending(path: id + ".m4a") }
}

struct Song: Codable, Identifiable, Equatable {
    var id = UUID()
    // Keep the 1.x URL field for imports. Bundled tracks have only a stable ID on disk.
    private var file: URL?
    private(set) var trackID: String?
    enum CodingKeys: String, CodingKey { case id, file = "url", trackID, duration, trimStart, trimEnd }
    init(url: URL, duration: Double, trimStart: Double? = nil, trimEnd: Double? = nil) {
        file = url
        self.duration = duration
        self.trimStart = trimStart
        self.trimEnd = trimEnd
    }
    init(_ track: LibraryTrack) {
        trackID = track.id
        duration = track.duration
    }
    var track: LibraryTrack? { trackID.flatMap { id in LibraryTrack.all.first { $0.id == id } } }
    var validSource: Bool { trackID == nil ? file?.isFileURL == true : file == nil && track != nil }
    var url: URL { track?.url ?? file ?? URL(fileURLWithPath: "/") }
    var name: String { track?.name ?? url.deletingPathExtension().lastPathComponent }
    var duration: Double
    var trimStart: Double?
    var trimEnd: Double?
    var playable: Double { duration - (trimStart ?? 0) - (trimEnd ?? 0) }
}

// These raw values are also stored in existing projects. Localize only the labels.
enum MediaOrder: String, Codable, CaseIterable {
    case oldest = "Älteste zuerst"
    case newest = "Neueste zuerst"
    case name = "Dateiname A–Z"
    case reverseName = "Dateiname Z–A"
    case random = "Zufällig"
    case manual = "Manuell"

    func sorted(_ clips: [Clip]) -> [Clip] {
        if self == .manual { return clips }
        if self == .random { return clips.shuffled() }
        return clips.sorted { a, b in
            if (self == .oldest || self == .newest), a.captured != b.captured {
                guard let x = a.captured else { return false }
                guard let y = b.captured else { return true }
                return self == .oldest ? x < y : x > y
            }
            let order = a.url.lastPathComponent.localizedStandardCompare(b.url.lastPathComponent)
            return order == (self == .reverseName || self == .newest ? .orderedDescending : .orderedAscending)
        }
    }
}

struct Intro: Codable, Equatable {
    var text = L("Mein Memory")
    var photo = true
    var duration = 3.0
}

struct FadeSettings: Codable, Equatable {
    var crossfade = 3.0
    var picture = 1.5
    var tail = 0.4
}

struct Settings: Codable, Equatable {
    var minimum = 1
    var maximum = 4
    var still = 4.0
    var video = 8.0
    var dissolve = 0.8
    var zoom = 0.07
    var gap = 0.004
    var seed = 0
    var style: MemoryStyle?
    var backdrop: Backdrop?
    var pan: Double?
    var galleryZoom: Double?
    var movement: Double {
        get {
            switch look {
            case .panorama: return pan ?? 0.03
            case .gallery: return galleryZoom ?? 0.04
            case .classic: return zoom
            case .stack, .slides: return 0
            }
        }
        set {
            switch look {
            case .panorama: pan = newValue
            case .gallery: galleryZoom = newValue
            case .classic: zoom = newValue
            case .stack, .slides: break
            }
        }
    }
    var look: MemoryStyle { style ?? .classic }
    var surface: Backdrop { backdrop ?? .preset(.linen) }
    var activeBackground: URL? { look == .stack ? surface.url : nil }
    // Older projects have no fade settings.
    private(set) var fades: FadeSettings?
    var transitions: FadeSettings {
        get { fades ?? FadeSettings() }
        set { fades = newValue }
    }
}

enum SwapItem: Equatable {
    case slide(UUID)
    case clip(UUID)
    case song(UUID)

    var id: UUID {
        switch self { case .slide(let id), .clip(let id), .song(let id): return id }
    }
    var isSong: Bool {
        if case .song = self { return true }
        return false
    }
    var isSlide: Bool {
        if case .slide = self { return true }
        return false
    }
}

struct Slide: Codable, Identifiable, Equatable {
    var id = UUID()
    var clips: [Clip]
    var layout = 0
    var intro: Intro?
    func duration(_ settings: Settings) -> Double {
        if let intro { return intro.duration }
        return clips.filter(\.video).map { $0.seconds(settings) }.max() ?? settings.still
    }
    // Manual edits may override the automatic grouping preference.
    var hasRoom: Bool { intro == nil && clips.count < 4 }
    var options: [Arrangement] { Layout.options(clips) }
    mutating func autoLayout() {
        let choices = options
        layout = choices.indices.min { choices[$0].loss < choices[$1].loss } ?? 0
    }

    var frames: [CGRect] {
        if clips.isEmpty { return [] }
        let options = self.options
        return options[layout % options.count].rects
    }
}

struct Project: Codable, Equatable {
    var version = 1
    var settings = Settings()
    var slides: [Slide] = []
    var music: [Song] = []
    var order: MediaOrder? = .oldest
    var videoAudio: Bool? = true
    var duck: Double? = 0.25
    var showMonths: Bool?
    var intro: Intro? { slides.first?.intro }
    var hasSound: Bool { !music.isEmpty || (videoAudio == true && media.contains(where: \.video)) }

    // A manually edited collage can contain more than one change of month.
    // Label each new month on that slide without regrouping the user's photos.
    func monthLabels(locale: Locale = appLocale) -> [Int: [String]] {
        guard showMonths == true else { return [:] }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "MMMM yyyy"
        var previous: String?
        var labels: [Int: [String]] = [:]
        for (index, slide) in slides.enumerated() {
            for clip in slide.clips {
                guard let date = clip.captured else { continue }
                let month = formatter.string(from: date)
                if previous != month && labels[index]?.contains(month) != true {
                    labels[index, default: []].append(month)
                }
                previous = month
            }
        }
        return labels
    }

    mutating func setIntro(_ value: Intro?) {
        if intro != nil {
            if let value { slides[0].intro = value }
            else { slides.removeFirst() }
        } else if let value {
            slides.insert(Slide(clips: [], intro: value), at: 0)
        }
    }
    var media: [Clip] { slides.flatMap(\.clips) }
    var sources: [URL] {
        media.map(\.url) + music.map(\.url) + [settings.activeBackground].compactMap { $0 }
    }

    mutating func arrange(_ clips: [Clip], from start: Int = 0) {
        let first = max(start, intro == nil ? 0 : 1)
        slides.replaceSubrange(first..., with: Layout.plan(clips, settings))
    }

    mutating func remove(_ id: UUID) {
        guard let index = slides.firstIndex(where: { $0.clips.contains { $0.id == id } }) else { return }
        remove(id, at: index)
    }

    private mutating func remove(_ id: UUID, at index: Int) {
        slides[index].clips.removeAll { $0.id == id }
        if slides[index].clips.isEmpty { slides.remove(at: index) }
        else { slides[index].autoLayout() }
    }

    // Append first, then remove the source. Its slide may disappear and shift the destination.
    mutating func move(_ clipID: UUID, into slideID: UUID) -> Int? {
        guard let to = slides.firstIndex(where: { $0.id == slideID }),
              slides[to].hasRoom,
              let from = slides.firstIndex(where: { $0.clips.contains { $0.id == clipID } }),
              from != to, let clip = slides[from].clips.first(where: { $0.id == clipID }) else { return nil }
        order = .manual
        slides[to].clips.append(clip)
        slides[to].autoLayout()
        remove(clipID, at: from)
        return slides.firstIndex { $0.id == slideID }
    }

    // The gap refers to the timeline before removing the source.
    func insertionSource(_ item: SwapItem, at gap: Int) -> Int? {
        guard (0...slides.count).contains(gap), gap > 0 || intro == nil else { return nil }
        let index: Int?
        switch item {
        case .song: return nil
        case .slide(let id): index = slides.firstIndex { $0.id == id && $0.intro == nil }
        case .clip(let id): index = slides.firstIndex { $0.clips.contains { $0.id == id } }
        }
        guard let from = index else { return nil }
        if item.isSlide || slides[from].clips.count == 1 {
            guard gap != from && gap != from + 1 else { return nil }
        }
        return from
    }

    mutating func insertSlide(for item: SwapItem, at gap: Int) -> Int? {
        guard let from = insertionSource(item, at: gap) else { return nil }
        let destination: Int
        let slide: Slide
        if case .clip(let id) = item, slides[from].clips.count > 1 {
            guard let clip = slides[from].clips.first(where: { $0.id == id }) else { return nil }
            slide = Slide(clips: [clip])
            remove(id, at: from)
            destination = gap
        } else {
            slide = slides.remove(at: from)
            destination = from < gap ? gap - 1 : gap
        }
        slides.insert(slide, at: destination)
        order = .manual
        return destination
    }

    mutating func swap(_ a: UUID, _ b: UUID) {
        if let i = slides.firstIndex(where: { $0.id == a }),
           let j = slides.firstIndex(where: { $0.id == b }) {
            guard slides[i].intro == nil, slides[j].intro == nil else { return }
            order = .manual
            slides.swapAt(i, j)
            return
        }
        guard let i = slides.firstIndex(where: { $0.clips.contains { $0.id == a } }),
              let j = slides.firstIndex(where: { $0.clips.contains { $0.id == b } }),
              let x = slides[i].clips.firstIndex(where: { $0.id == a }),
              let y = slides[j].clips.firstIndex(where: { $0.id == b }) else { return }
        order = .manual
        let tmp = slides[i].clips[x]
        slides[i].clips[x] = slides[j].clips[y]
        slides[j].clips[y] = tmp
        slides[i].autoLayout()
        if i != j { slides[j].autoLayout() }
    }

    static func read(_ url: URL) throws -> Project {
        let p = try JSONDecoder().decode(Project.self, from: Data(contentsOf: url))
        let s = p.settings
        let ids = p.slides.map(\.id) + p.media.map(\.id) + p.music.map(\.id)
        guard p.version == 1, Set(ids).count == ids.count,
              s.surface.url?.isFileURL != false,
              (1...4).contains(s.maximum), (1...s.maximum).contains(s.minimum),
              (0.5...120).contains(s.still), (0.1...3600).contains(s.video),
              (0...0.2).contains(s.pan ?? 0), (0...0.2).contains(s.galleryZoom ?? 0),
              (0...3).contains(s.dissolve), (0...0.2).contains(s.zoom),
              (0...0.02).contains(s.gap), (0...10000).contains(s.seed),
              (0...1).contains(p.duck ?? 0.25),
              (0...60).contains(s.transitions.crossfade), (0...120).contains(s.transitions.picture),
              (0...10).contains(s.transitions.tail),
              p.slides.enumerated().allSatisfy({ i, slide in
                  if let intro = slide.intro {
                      return i == 0 && slide.clips.isEmpty && (0.5...120).contains(intro.duration)
                  }
                  return (1...4).contains(slide.clips.count) && slide.layout >= 0
              }),
              p.media.allSatisfy({ c in
                  c.url.isFileURL && c.aspect > 0 && c.aspect < 10000 && c.start >= 0 &&
                  (c.duration.map { $0 > c.start && $0 < 864000 } ?? true) && (c.length ?? 1) > 0
              }), p.music.allSatisfy({ $0.validSource && $0.duration >= 0.1 && $0.duration < 864000 &&
                  ($0.trimStart ?? 0) >= 0 && ($0.trimEnd ?? 0) >= 0 && $0.playable >= 0.09999 })
        else { throw Problem(L("Das Projekt enthält ungültige Daten oder benötigt eine neuere Version.")) }
        return p
    }
}

struct Arrangement {
    var rects: [CGRect]
    var loss: Double
}

enum Layout {
    static let canvas = CGRect(x: 0, y: 0, width: 16, height: 9)

    // Split the frame recursively, giving each group its ideal width or height.
    indirect enum Tree {
        case tile
        case split(Bool, Tree, Tree)
        var count: Int {
            switch self {
            case .tile: return 1
            case let .split(_, a, b): return a.count + b.count
            }
        }
        func aspect(_ ratios: ArraySlice<Double>) -> Double {
            switch self {
            case .tile: return ratios.first!
            case let .split(horizontal, a, b):
                let x = a.aspect(ratios.prefix(a.count)), y = b.aspect(ratios.dropFirst(a.count))
                return horizontal ? x + y : x * y / (x + y)
            }
        }
        func frames(_ box: CGRect, _ ratios: ArraySlice<Double>) -> [CGRect] {
            switch self {
            case .tile: return [box]
            case let .split(horizontal, a, b):
                let left = ratios.prefix(a.count), right = ratios.dropFirst(a.count)
                let x = a.aspect(left), y = b.aspect(right)
                let ideal = (horizontal ? x : y) / (x + y)
                let balanced = Double(a.count) / Double(count)
                let fraction = max(balanced * 0.74, min(1 - (1 - balanced) * 0.74, ideal * 0.75 + balanced * 0.25))
                let (r1, r2) = box.divided(atDistance: (horizontal ? box.width : box.height) * fraction,
                                          from: horizontal ? .minXEdge : .minYEdge)
                return a.frames(r1, left) + b.frames(r2, right)
            }
        }
    }

    static let trees: [[Tree]] = {
        let t = Tree.tile
        func row(_ a: Tree, _ b: Tree) -> Tree { .split(true, a, b) }
        func col(_ a: Tree, _ b: Tree) -> Tree { .split(false, a, b) }
        let h = row(t,t), v = col(t,t)
        return [[], [t], [h, v], [row(t,v), row(v,t), row(t,h), col(t,h), col(h,t)],
                [col(h,h), row(v,v), row(h,h), row(t,col(t,v)), row(col(t,v),t),
                 row(t,col(t,h)), row(col(h,t),t), row(h,v), row(v,h)]]
    }()

    static func options(_ clips: [Clip]) -> [Arrangement] {
        let ratios = clips.map { min(5, max(0.2, $0.aspect)) }[...]
        return trees[clips.count].map { tree in
            let rects = tree.frames(canvas, ratios)
            let loss = zip(rects, ratios).reduce(0.0) { total, pair in
                let ratio = pair.0.width / pair.0.height / pair.1
                return total + pow(1 - min(ratio, 1 / ratio), 1.4)
            }
            return Arrangement(rects: rects, loss: loss)
        }
    }

    // Dynamic programming keeps the file order and accounts for the next groups too.
    static func plan(_ clips: [Clip], _ s: Settings) -> [Slide] {
        let n = clips.count
        var costs = Array(repeating: Double.infinity, count: n + 1)
        var picks = Array(repeating: (1, 0), count: n)
        costs[n] = 0
        // Repeatable variation without a short, visible pattern in same-format albums.
        var random = UInt64(s.seed) + 1
        for i in (0..<n).reversed() {
            random = random &* 6364136223846793005 &+ 1442695040888963407
            let preference = [1, 2, 3, 4, 1, 2, 3, 4, 1, 2, 3][Int(random >> 32) % 11]
            let maxCount = min(n - i, s.maximum)
            for count in min(s.minimum, maxCount)...maxCount {
                let group = Array(clips[i..<(i + count)])
                let videos = group.filter(\.video).count
                for (j, option) in options(group).enumerated() {
                    let variation = Double((Int(random >> 24) + j * 13) % 19) * 0.003
                    var cost = costs[i + count] + option.loss + 0.13 + variation
                    if preference == count { cost -= 0.13 * Double(count) }
                    if count < s.minimum { cost += 2 }
                    if count > 1 { cost += Double(videos) * 1.5 }
                    if cost < costs[i] {
                        costs[i] = cost
                        picks[i] = (count, j)
                    }
                }
            }
        }
        var result: [Slide] = []
        var index = 0
        while index < n {
            let (count, layout) = picks[index]
            result.append(Slide(clips: Array(clips[index..<(index + count)]), layout: layout))
            index += count
        }
        return result
    }
}

struct Timeline {
    struct Entry {
        let start: Double
        let duration: Double
        let overlap: Double
        var end: Double { start + duration }
    }
    struct Ending {
        var picture = 0.0
        var tail = 0.0
        var total: Double { picture + tail }

        func brightness(remaining: Double) -> Double {
            guard picture > 0 else { return 1 }
            let t = min(1, max(0, (remaining - tail) / picture))
            return t * t * (3 - 2 * t)
        }
    }
    private(set) var ending = Ending()
    var entries: [Entry] = []
    var duration: Double { entries.last?.end ?? 0 }
    init(_ project: Project) {
        let fades = project.settings.transitions
        for (index, slide) in project.slides.enumerated() {
            var duration = slide.duration(project.settings)
            let overlap = min(project.settings.dissolve, duration * 0.4, (entries.last?.duration ?? 0) * 0.4)
            if index == project.slides.count - 1, fades.picture > 0 {
                let tail = project.music.isEmpty ? 0 : fades.tail
                // Extend only stills, keeping the incoming dissolve and all earlier cuts fixed.
                if slide.intro == nil && !slide.clips.contains(where: \.video) {
                    ending = Ending(picture: fades.picture, tail: tail)
                    duration = max(duration, overlap + ending.total)
                } else {
                    let available = duration - overlap
                    let limitedTail = min(tail, available / 3)
                    ending = Ending(picture: min(fades.picture, available - limitedTail), tail: limitedTail)
                }
            }
            entries.append(Entry(start: (entries.last?.end ?? 0) - overlap, duration: duration, overlap: overlap))
        }
    }
    func index(_ time: Double) -> Int {
        var low = 0, high = entries.count
        while low + 1 < high {
            let mid = (low + high) / 2
            if entries[mid].start <= time { low = mid } else { high = mid }
        }
        return low
    }
}

func timestamp(_ seconds: Double) -> String {
    let n = max(0, Int(seconds))
    return n >= 3600 ? String(format: "%d:%02d:%02d", n / 3600, n / 60 % 60, n % 60)
                     : String(format: "%d:%02d", n / 60, n % 60)
}
