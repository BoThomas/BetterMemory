import SwiftUI
import AVFoundation
import UniformTypeIdentifiers

enum Panel: String, CaseIterable {
    case film = "Film", slide = "Slide", music = "Musik"
}

@MainActor
final class Playback: ObservableObject {
    @Published var frame: CGImage?
    @Published var position = 0.0
    @Published var failure: String?
    @Published var preparing = false
    var task: Task<Void, Never>?
    var player: AVPlayer?

    func stop() {
        task?.cancel()
        task = nil
        player?.pause()
        player = nil
        preparing = false
    }
    func show(_ p: Project, time: Double, single: Int? = nil, moving: Bool = false,
              changed: @escaping (Int?) -> Void = { _ in }) {
        stop()
        failure = nil
        position = time
        guard !p.slides.isEmpty else { frame = nil; return }
        preparing = moving && p.hasSound
        task = Task {
            do {
                if !moving { try await Task.sleep(nanoseconds: 35_000_000) }
                let renderer = Renderer(p, width: moving ? 1024 : 1440)
                let timeline = renderer.timeline
                let plan = moving ? try await soundtrack(p, duration: timeline.duration) : nil
                defer { withExtendedLifetime(plan) {} }
                if let plan {
                    try Task.checkCancellation()
                    let item = AVPlayerItem(asset: plan.composition)
                    item.audioMix = plan.mix
                    let sound = AVPlayer(playerItem: item)
                    player = sound
                    await sound.seek(to: secondsTime(time), toleranceBefore: .zero, toleranceAfter: .zero)
                }
                var t = time
                var start: Double?
                var lastIndex = -1
                repeat {
                    try Task.checkCancellation()
                    let cg = try await renderer.preview(t, single: single)
                    try Task.checkCancellation()
                    if preparing { preparing = false }
                    frame = cg
                    position = t
                    if !moving { return }
                    if start == nil {
                        start = ProcessInfo.processInfo.systemUptime
                        player?.play()
                    }
                    let index = timeline.index(t)
                    if lastIndex != index { changed(index); lastIndex = index }
                    let wait = max(0.001, 1 / 30.0 + t - time - (ProcessInfo.processInfo.systemUptime - start!))
                    try await Task.sleep(nanoseconds: UInt64(wait * 1e9))
                    t = time + ProcessInfo.processInfo.systemUptime - start!
                } while t < timeline.duration
                position = timeline.duration
                changed(nil)
            } catch {
                if !Task.isCancelled {
                    frame = nil
                    preparing = false
                    failure = error.localizedDescription
                    changed(nil)
                }
            }
        }
    }
}

@MainActor
final class Editor: ObservableObject {
    @Published private(set) var project = Project()
    @Published var file: URL?
    @Published var selection = 0
    @Published var selectedClip: UUID?
    @Published var tab: Panel = .film
    @Published var playing = false
    @Published var progress = 0.0
    @Published var operation: String?
    @Published var message: String?
    @Published var exported: URL?
    @Published var dirty = false
    @Published var showingExport = false
    @Published var width = 1920
    let preview = Playback()
    var timeline = Timeline(Project())
    var worker: Task<Void, Never>?
    private var autosave: Task<Void, Never>?
    private var history: [(Project, Int)] = []
    private var future: [(Project, Int)] = []
    private var group: String?
    private var lastChange = Date.distantPast
    private var saved = Project()
    private let recovery: URL

    init(recovery: URL = URL.applicationSupportDirectory.appending(path: "BetterMemory/Entwurf.bettermemory")) {
        self.recovery = recovery
    }

    var empty: Bool { project.slides.isEmpty }
    var busy: Bool { operation != nil }
    var canUndo: Bool { !history.isEmpty && !busy }
    var canRedo: Bool { !future.isEmpty && !busy }
    var slide: Slide? { project.slides.indices.contains(selection) ? project.slides[selection] : nil }
    var hasDraft: Bool { FileManager.default.fileExists(atPath: recovery.path) }
    var title: String { (file?.deletingPathExtension().lastPathComponent ?? "Unbenannt") + (dirty ? " •" : "") }

    func pause() {
        guard playing else { return }
        preview.stop()
        playing = false
    }
    func play() {
        guard !empty, !busy else { return }
        if playing { pause(); return }
        selectedClip = nil
        playing = true
        let t = preview.position >= timeline.duration - 0.03 ? 0 : preview.position
        preview.show(project, time: t, moving: true) { [weak self] index in
            guard let self else { return }
            if let index { selection = index } else { pause() }
        }
    }
    func seek(_ t: Double) {
        guard !empty else { return }
        pause()
        selection = timeline.index(t)
        selectedClip = nil
        preview.show(project, time: t)
    }
    func select(_ index: Int) {
        pause()
        selection = min(max(0, index), max(0, project.slides.count - 1))
        if slide?.clips.contains(where: { $0.id == selectedClip }) != true { selectedClip = nil }
        preview.show(project, time: empty ? 0 : timeline.entries[selection].start, single: selection)
    }

    private func restore(_ p: Project, at index: Int) {
        project = p
        timeline = Timeline(p)
        dirty = p != saved
        select(index)
        autosave?.cancel()
        if dirty {
            autosave = Task {
                try? await Task.sleep(nanoseconds: 600_000_000)
                if !Task.isCancelled { persistDraft() }
            }
        }
    }

    func edit(_ key: String? = nil, focus: Int? = nil, _ body: (inout Project) -> Void) {
        guard !busy else { return }
        var copy = project
        body(&copy)
        guard copy != project else { return }
        if key == nil || key != group || Date().timeIntervalSince(lastChange) > 0.65 {
            history.append((project, selection))
            if history.count > 80 { history.removeFirst() }
        }
        group = key
        lastChange = Date()
        future.removeAll()
        restore(copy, at: focus ?? selection)
    }
    func undo() {
        guard canUndo, let previous = history.popLast() else { return }
        group = nil
        future.append((project, selection))
        restore(previous.0, at: previous.1)
    }
    func redo() {
        guard canRedo, let next = future.popLast() else { return }
        group = nil
        history.append((project, selection))
        restore(next.0, at: next.1)
    }
    func exchange(_ source: SwapItem, _ target: SwapItem) -> Bool {
        guard !busy, source != target, source.isSlide == target.isSlide else { return false }
        func locate(_ item: SwapItem) -> Int? {
            project.slides.firstIndex { slide in
                guard slide.intro == nil else { return false }
                return item.isSlide ? slide.id == item.id : slide.clips.contains { $0.id == item.id }
            }
        }
        guard locate(source) != nil, let index = locate(target) else { return false }
        edit(focus: index) { $0.swap(source.id, target.id) }
        selectedClip = source.isSlide ? nil : source.id
        return true
    }

    func chooseClip(_ id: UUID) {
        pause()
        selectedClip = id
        tab = .slide
    }

    func dropMusic(_ urls: [URL]) -> Bool {
        let audio = urls.filter { url in
            url.isFileURL && (UTType(filenameExtension: url.pathExtension)?.conforms(to: .audio) == true ||
                ["mp3","m4a","aac","wav","aiff","aif","flac","caf"].contains(url.pathExtension.lowercased()))
        }
        guard !busy, !audio.isEmpty else { return false }
        add(audio, music: true)
        return true
    }

    func sort(_ order: MediaOrder) {
        guard order != .manual else { edit { $0.order = .manual }; return }
        let media = project.media
        if (order == .oldest || order == .newest) && media.contains(where: { $0.captured == nil }) {
            // Old projects have no capture dates. Resolve them only when requested.
            pause()
            operation = "Aufnahmedaten werden gelesen"
            progress = 0
            worker = Task {
                var dated = media
                for i in dated.indices {
                    if Task.isCancelled { break }
                    if dated[i].captured == nil {
                        dated[i].captured = try? await Media.clip(dated[i].url).captured
                    }
                    progress = Double(i + 1) / Double(dated.count)
                }
                operation = nil
                guard !Task.isCancelled else { return }
                edit(focus: 0) { $0.order = order; $0.arrange(order.sorted(dated)) }
            }
        } else {
            edit(focus: 0) { $0.order = order; $0.arrange(order.sorted(media)) }
        }
    }

    func importFiles(music: Bool = false, folder: Bool = false) {
        guard !busy else { return }
        pause()
        let panel = NSOpenPanel()
        panel.canChooseDirectories = folder
        panel.canChooseFiles = !folder
        panel.allowsMultipleSelection = true
        if !folder { panel.allowedContentTypes = music ? [.audio] : [.image, .movie] }
        panel.prompt = "Hinzufügen"
        guard panel.runModal() == .OK else { return }
        add(panel.urls, music: music)
    }
    func add(_ urls: [URL], music: Bool) {
        guard !busy else { return }
        pause()
        progress = 0
        operation = music ? "Musik wird geladen" : "Medien werden eingelesen"
        worker = Task {
            let files = music ? urls : await Task.detached { Media.files(urls) }.value
            var clips: [Clip] = [], tracks: [Song] = [], bad: [String] = []
            for (i, url) in files.enumerated() {
                if Task.isCancelled { break }
                do {
                    if music { tracks.append(try await Media.song(url)) }
                    else { clips.append(try await Media.clip(url)) }
                } catch { bad.append(url.lastPathComponent) }
                if i % 10 == 0 { progress = Double(i + 1) / Double(files.count) }
            }
            operation = nil
            guard !Task.isCancelled else { return }
            if files.isEmpty { message = "Keine unterstützten Medien gefunden." }
            if !bad.isEmpty { message = "\(bad.count) Dateien übersprungen.\n" + bad.prefix(6).joined(separator: "\n") }
            if !tracks.isEmpty {
                edit { $0.music += tracks }
                tab = .music
            }
            if !clips.isEmpty {
                let order = project.order ?? .manual
                if order == .manual {
                    let slides = Layout.plan(clips, project.settings)
                    edit(focus: project.slides.count) { $0.slides += slides }
                } else {
                    edit(focus: 0) { $0.arrange(order.sorted($0.media + clips)) }
                }
                tab = .film
            }
        }
    }

    private func write(_ url: URL) throws {
        try JSONEncoder().encode(project).write(to: url, options: .atomic)
    }
    func persistDraft() {
        guard dirty else { return }
        do {
            try FileManager.default.createDirectory(at: recovery.deletingLastPathComponent(), withIntermediateDirectories: true)
            try write(recovery)
        } catch { message = error.localizedDescription }
    }
    @discardableResult
    func save(as new: Bool = false) -> Bool {
        guard !busy else { return false }
        pause()
        var dest = file
        if new || dest == nil {
            let panel = NSSavePanel()
            panel.nameFieldStringValue = file?.lastPathComponent ?? "Mein Film.bettermemory"
            panel.allowedContentTypes = [UTType(exportedAs: "de.bothomas.bettermemory.project")]
            guard panel.runModal() == .OK else { return false }
            dest = panel.url
        }
        guard let dest else { return false }
        do {
            try write(dest)
            file = dest
            saved = project
            dirty = false
            autosave?.cancel()
            return true
        } catch { message = error.localizedDescription; return false }
    }
    func confirmClose() -> Bool {
        guard dirty else { return true }
        pause()
        let alert = NSAlert()
        alert.messageText = "Änderungen an diesem Film sichern?"
        alert.informativeText = "Beim Verwerfen gehen die ungesicherten Änderungen verloren."
        for text in ["Sichern", "Abbrechen", "Verwerfen"] { alert.addButton(withTitle: text) }
        alert.buttons[1].keyEquivalent = "\u{1b}"
        switch alert.runModal() {
        case .alertFirstButtonReturn: return save()
        case .alertThirdButtonReturn:
            autosave?.cancel()
            dirty = false
            if (try? Project.read(recovery)) == project { try? FileManager.default.removeItem(at: recovery) }
            return true
        default: return false
        }
    }

    func open(new: Bool = false, url: URL? = nil, draft: Bool = false) {
        guard !busy else { return }
        pause()
        var dest = draft ? recovery : url
        if !new && dest == nil {
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [UTType(exportedAs: "de.bothomas.bettermemory.project"), .json]
            guard panel.runModal() == .OK else { return }
            dest = panel.url
        }
        do {
            let loaded = try dest.map(Project.read) ?? Project()
            guard confirmClose() else { return }
            history.removeAll()
            future.removeAll()
            group = nil
            file = draft ? nil : dest
            saved = draft ? Project() : loaded
            tab = .film
            restore(loaded, at: 0)
            let missing = (loaded.media.map(\.url) + loaded.music.map(\.url)).filter { !FileManager.default.fileExists(atPath: $0.path) }
            if !missing.isEmpty { message = "Bitte stelle \(missing.count) fehlende Dateien wieder her.\n" + missing.prefix(4).map(\.path).joined(separator: "\n") }
        } catch { message = error.localizedDescription }
    }

    func export() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = (file?.deletingPathExtension().lastPathComponent ?? "Mein Film") + ".mp4"
        panel.allowedContentTypes = [.mpeg4Movie]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let originals = project.media.map(\.url) + project.music.map(\.url)
        guard !originals.contains(where: { $0.resolvingSymlinksInPath().path.lowercased() == url.resolvingSymlinksInPath().path.lowercased() })
        else { message = "Bitte wähle einen anderen Namen. Diese Datei ist Teil des Films."; return }
        progress = 0
        operation = "Film wird exportiert"
        let snapshot = project
        worker = Task {
            defer { operation = nil }
            do {
                try await Movie.write(snapshot, to: url, width: width) { value in
                    Task { @MainActor in self.progress = value }
                }
                exported = url
            } catch {
                if !Task.isCancelled { message = error.localizedDescription }
            }
        }
    }
}
