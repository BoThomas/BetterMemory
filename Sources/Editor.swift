import SwiftUI
import AVFoundation
import UniformTypeIdentifiers

enum Panel: String, CaseIterable {
    case memory = "Memory", slide = "Slide", music = "Musik", bookends = "Anfang & Ende"
}

@MainActor
final class Playback: ObservableObject {
    @Published var frame: CGImage?
    @Published var position = 0.0
    @Published var failure: String?
    @Published var preparing = false
    var task: Task<Void, Never>?
    var player: AVPlayer?
    private(set) var singleSlide: Int?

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
        singleSlide = single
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
    @Published var tab: Panel = .memory
    @Published var playing = false
    @Published var dragSource: SwapItem?
    @Published var progress = 0.0
    @Published var operation: String?
    @Published var message: String?
    @Published var exported: URL?
    @Published var dirty = false
    @Published var showingExport = false
    @Published var showingLibrary = false
    @Published var width = 1920
    let preview = Playback()
    var timeline = Timeline(Project())
    private(set) var presentation = SlidePresentation(Project())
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
    var title: String { (file?.deletingPathExtension().lastPathComponent ?? L("Unbenannt")) + (dirty ? " •" : "") }

    func pause() {
        guard playing else { return }
        preview.stop()
        playing = false
    }
    func browseMusic() {
        guard !busy, !showingExport else { return }
        pause()
        showingLibrary = true
    }

    func addTrack(_ track: LibraryTrack) {
        edit { $0.music.append(Song(track)) }
        tab = .music
    }
    func play() {
        guard !empty, !busy, !showingLibrary else { return }
        if playing { pause(); return }
        selectedClip = nil
        playing = true
        let t = preview.position >= timeline.duration - 0.03 ? 0 : preview.position
        preview.show(project, time: t, moving: true) { [weak self] index in
            guard let self else { return }
            if let index { selection = index } else { pause() }
        }
    }
    func seek(_ seconds: Double) {
        guard !empty, seconds.isFinite else { return }
        let t = min(timeline.duration, max(0, seconds))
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

    func setFade(_ key: WritableKeyPath<FadeSettings, Double>, seconds: Double, maximum: Double) {
        guard seconds.isFinite else { return }
        let value = (min(maximum, max(0, seconds)) * 100).rounded() / 100
        guard value != project.settings.transitions[keyPath: key] else { return }
        edit(String(describing: key), fadeOnly: true) { $0.settings.transitions[keyPath: key] = value }
    }

    private func restore(_ p: Project, at index: Int, fadeOnly: Bool = false) {
        project = p
        timeline = Timeline(p)
        presentation = SlidePresentation(p)
        dirty = p != saved
        // The isolated slide preview never renders a fade. Keep it and its selection
        // stable while dragging, even if the total duration is changing.
        if !fadeOnly || preview.singleSlide != index { select(index) }
        autosave?.cancel()
        if dirty {
            autosave = Task {
                try? await Task.sleep(nanoseconds: 600_000_000)
                if !Task.isCancelled { persistDraft() }
            }
        }
    }

    func edit(_ key: String? = nil, focus: Int? = nil, fadeOnly: Bool = false, _ body: (inout Project) -> Void) {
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
        restore(copy, at: focus ?? selection, fadeOnly: fadeOnly)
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

    func setCount(_ value: Int, minimum: Bool) {
        edit(focus: 0) { project in
            if minimum {
                project.settings.minimum = value
                project.settings.maximum = max(value, project.settings.maximum)
            } else {
                project.settings.maximum = value
                project.settings.minimum = min(value, project.settings.minimum)
            }
            project.arrange(project.media)
        }
    }

    enum Rearrangement { case all, fromCurrent, afterCurrent }

    func rearrange(_ scope: Rearrangement) {
        let start: Int
        switch scope {
        case .all: start = 0
        case .fromCurrent: start = selection
        case .afterCurrent: start = selection + 1
        }
        let clips = project.slides.dropFirst(start).flatMap(\.clips)
        guard !clips.isEmpty else { return }
        edit(focus: scope == .all ? 0 : selection) { project in
            project.settings.seed = (project.settings.seed + 1) % 10000
            project.arrange(clips, from: start)
        }
    }

    func remove(_ item: SwapItem) {
        edit { project in
            switch item {
            case .clip(let id): project.remove(id)
            case .slide(let id): project.slides.removeAll { $0.id == id }
            case .song(let id): project.music.removeAll { $0.id == id }
            }
        }
    }

    func trimSong(_ id: UUID, _ key: WritableKeyPath<Song, Double?>, seconds: Double) {
        guard seconds.isFinite, let index = project.music.firstIndex(where: { $0.id == id }) else { return }
        let song = project.music[index]
        let previous = song[keyPath: key] ?? 0
        let value = max(0, min(song.playable + previous - 0.1, seconds))
        // Focusing a number field can send its initial zero back to the binding.
        guard value != previous else { return }
        edit("\(id)\(key)") { $0.music[index][keyPath: key] = value == 0 ? nil : value }
    }

    func moveSong(_ id: UUID, relativeTo target: UUID, after: Bool) -> Bool {
        guard !busy, id != target, let from = project.music.firstIndex(where: { $0.id == id }),
              let to = project.music.firstIndex(where: { $0.id == target }) else { return false }
        let destination = to + (after ? 1 : 0)
        guard destination != from && destination != from + 1 else { return false }
        edit { $0.music.move(fromOffsets: [from], toOffset: destination) }
        return true
    }

    func draggedClip(_ source: SwapItem) -> UUID? {
        switch source {
        case .song: return nil
        case .clip(let id): return id
        case .slide(let id):
            guard let slide = project.slides.first(where: { $0.id == id }),
                  slide.clips.count == 1 else { return nil }
            return slide.clips[0].id
        }
    }

    func insertSlide(for item: SwapItem, at gap: Int) -> Bool {
        guard !busy else { return false }
        var copy = project
        guard let index = copy.insertSlide(for: item, at: gap) else { return false }
        edit(focus: index) { $0 = copy }
        selectedClip = item.isSlide ? nil : item.id
        return true
    }

    func move(_ clipID: UUID, into slideID: UUID) -> Bool {
        guard !busy else { return false }
        var copy = project
        guard let index = copy.move(clipID, into: slideID) else { return false }
        edit(focus: index) { $0 = copy }
        selectedClip = clipID
        return true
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

    func chooseLayout(_ index: Int?, for slideID: UUID) {
        guard let slide, slide.id == slideID, slide.clips.count > 1 else { return }
        let position = selection
        edit { project in
            if let index {
                guard slide.options.indices.contains(index) else { return }
                project.slides[position].layout = index
            } else {
                project.slides[position].autoLayout()
            }
        }
    }

    func chooseClip(_ id: UUID) {
        pause()
        selectedClip = id
        tab = .slide
    }

    enum ImportTarget: Equatable { case slide(UUID), gap(Int) }

    func dropFiles(_ urls: [URL], at target: ImportTarget? = nil) -> Bool {
        guard !busy else { return false }
        let projects = urls.filter { $0.isFileURL && !$0.hasDirectoryPath && $0.pathExtension.lowercased() == "bettermemory" }
        if let file = projects.first {
            guard urls.count == 1 else {
                message = L("Bitte ziehe zum Öffnen nur eine Projektdatei ins Fenster.")
                return false
            }
            open(url: file)
            return true
        }
        let local = urls.filter { url in
            url.isFileURL && (url.hasDirectoryPath || Media.isVisual(url) || Media.isAudio(url) ||
                (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true)
        }
        guard !local.isEmpty else { return false }
        if let target, local.contains(where: { Media.isVisual($0) || $0.hasDirectoryPath }) {
            switch target {
            case .slide(let id):
                guard project.slides.contains(where: { $0.id == id && $0.hasRoom }) else { return false }
            case .gap(let index):
                guard (0...project.slides.count).contains(index), index > 0 || project.intro == nil else { return false }
            }
        }
        add(local, as: .automatic, at: target)
        return true
    }

    // Loading missing dates is a single undoable edit, including for projects from 1.0.
    private func withDates(focus: Int, _ change: @escaping (inout Project) -> Void) {
        guard !busy else { return }
        let missing = project.media.filter { $0.captured == nil }
        guard !missing.isEmpty else { edit(focus: focus, change); return }
        pause()
        operation = L("Aufnahmedaten werden gelesen")
        progress = 0
        worker = Task {
            var dates: [UUID: Date] = [:]
            for (i, clip) in missing.enumerated() {
                if Task.isCancelled { break }
                dates[clip.id] = try? await Media.clip(clip.url).captured
                progress = Double(i + 1) / Double(missing.count)
            }
            operation = nil
            guard !Task.isCancelled else { return }
            edit(focus: focus) { project in
                for i in project.slides.indices {
                    for j in project.slides[i].clips.indices {
                        let id = project.slides[i].clips[j].id
                        if let date = dates[id] { project.slides[i].clips[j].captured = date }
                    }
                }
                change(&project)
            }
        }
    }

    func displayMonths(_ enabled: Bool) {
        if enabled { withDates(focus: selection) { $0.showMonths = true } }
        else { edit { $0.showMonths = nil } }
    }

    func sort(_ order: MediaOrder) {
        guard order != .manual else { edit { $0.order = .manual }; return }
        let apply: (inout Project) -> Void = { project in
            project.order = order
            project.arrange(order.sorted(project.media))
        }
        if order == .oldest || order == .newest { withDates(focus: 0, apply) }
        else { edit(focus: 0, apply) }
    }

    func importFiles(music: Bool = false, folder: Bool = false) {
        guard !busy else { return }
        pause()
        let panel = NSOpenPanel()
        panel.canChooseDirectories = folder
        panel.canChooseFiles = !folder
        panel.allowsMultipleSelection = true
        if !folder { panel.allowedContentTypes = music ? [.audio] : [.image, .movie] }
        panel.prompt = L("Hinzufügen")
        guard panel.runModal() == .OK else { return }
        add(panel.urls, as: music ? .music : .visual)
    }

    enum ImportKind { case visual, music, automatic }

    private func place(_ clips: [Clip], tracks: [Song], at target: ImportTarget) {
        var copy = project
        var remaining = clips[...]
        let destination: Int
        let gap: Int
        switch target {
        case .slide(let id):
            guard let i = copy.slides.firstIndex(where: { $0.id == id }), copy.slides[i].hasRoom else { return }
            let count = min(remaining.count, 4 - copy.slides[i].clips.count)
            copy.slides[i].clips += remaining.prefix(count)
            copy.slides[i].autoLayout()
            remaining = remaining.dropFirst(count)
            destination = i
            gap = i + 1
        case .gap(let index):
            guard (0...copy.slides.count).contains(index), index > 0 || copy.intro == nil else { return }
            destination = index
            gap = index
        }
        if !remaining.isEmpty {
            let inserted = Layout.plan(Array(remaining), copy.settings)
            copy.slides.insert(contentsOf: inserted, at: gap)
        }
        copy.order = .manual
        copy.music += tracks
        edit(focus: destination) { $0 = copy }
        selectedClip = clips.first?.id
    }

    func add(_ urls: [URL], as kind: ImportKind, at target: ImportTarget? = nil) {
        guard !busy else { return }
        pause()
        progress = 0
        operation = kind == .music ? L("Musik wird geladen") : L("Medien werden eingelesen")
        worker = Task {
            let files = kind == .music ? urls : await Task.detached { Media.files(urls) }.value
            var clips: [Clip] = [], tracks: [Song] = [], bad: [String] = []
            for (i, url) in files.enumerated() {
                if Task.isCancelled { break }
                do {
                    if kind == .music || (kind == .automatic && Media.isAudio(url)) {
                        tracks.append(try await Media.song(url))
                    } else {
                        clips.append(try await Media.clip(url))
                    }
                } catch { bad.append(url.lastPathComponent) }
                if i % 10 == 0 { progress = Double(i + 1) / Double(files.count) }
            }
            operation = nil
            guard !Task.isCancelled else { return }
            if files.isEmpty { message = L("Keine unterstützten Medien gefunden.") }
            if !bad.isEmpty { message = (bad.count == 1 ? L("Eine Datei übersprungen.") : L("%ld Dateien übersprungen.", bad.count)) + "\n" + bad.prefix(6).joined(separator: "\n") }
            guard !tracks.isEmpty || !clips.isEmpty else { return }
            if let target, !clips.isEmpty {
                place(clips, tracks: tracks, at: target)
                return
            }
            let order = project.order ?? .manual
            let focus = clips.isEmpty ? selection : (order == .manual ? project.slides.count : 0)
            edit(focus: focus) { project in
                project.music += tracks
                guard !clips.isEmpty else { return }
                if order == .manual {
                    project.slides += Layout.plan(clips, project.settings)
                } else {
                    project.arrange(order.sorted(project.media + clips))
                }
            }
            tab = clips.isEmpty ? .music : .memory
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
            panel.nameFieldStringValue = file?.lastPathComponent ?? L("Mein Memory") + ".bettermemory"
            panel.allowedContentTypes = [UTType(exportedAs: "app.bettermemory.mac.project")]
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
        alert.messageText = L("Änderungen an diesem Memory sichern?")
        alert.informativeText = L("Beim Verwerfen gehen die ungesicherten Änderungen verloren.")
        for text in [L("Sichern"), L("Abbrechen"), L("Verwerfen")] { alert.addButton(withTitle: text) }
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
            panel.allowedContentTypes = [UTType(exportedAs: "app.bettermemory.mac.project"), .json]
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
            tab = .memory
            restore(loaded, at: 0)
            let missing = loaded.sources.filter { !FileManager.default.fileExists(atPath: $0.path) }
            if !missing.isEmpty { message = (missing.count == 1 ? L("Bitte stelle die fehlende Datei wieder her.") : L("Bitte stelle %ld fehlende Dateien wieder her.", missing.count)) + "\n" + missing.prefix(4).map(\.path).joined(separator: "\n") }
        } catch { message = error.localizedDescription }
    }

    func export() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = (file?.deletingPathExtension().lastPathComponent ?? L("Mein Memory")) + ".mp4"
        panel.allowedContentTypes = [.mpeg4Movie]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let originals = project.sources
        guard !originals.contains(where: { $0.resolvingSymlinksInPath().path.lowercased() == url.resolvingSymlinksInPath().path.lowercased() })
        else { message = L("Bitte wähle einen anderen Namen. Diese Datei ist Teil dieses Memorys."); return }
        progress = 0
        operation = L("Memory wird exportiert")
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
