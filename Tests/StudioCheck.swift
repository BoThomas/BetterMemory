import SwiftUI
@main struct UITest {
    @MainActor static func checkPlacement(_ sample: Project) async throws {
        let editor = Editor(recovery: URL(fileURLWithPath: ".build/placement-draft.bettermemory"))
        editor.edit { $0 = sample }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let view = SwapView(frame: NSRect(x: 0, y: 0, width: 128, height: 72))
        view.editor = editor
        let photo = sample.media[0].url
        let video = sample.slides[1].clips[0].url
        view.gap = 1
        precondition(board.writeObjects([video as NSURL]))
        let insert = view.fileDestination(board)!
        precondition(insert.action == .files([video], .gap(1)) && view.perform(insert))
        await editor.worker?.value
        precondition(editor.selection == 1 && editor.slide?.clips.first?.video == true)
        precondition(editor.project.slides[2] == sample.slides[1])
        editor.undo()
        precondition(editor.project == sample)
        view.gap = nil
        view.thumbnail = sample.slides[0]
        board.clearContents()
        precondition(board.writeObjects([photo as NSURL, video as NSURL]))
        let add = view.fileDestination(board)!
        precondition(add.action == .files([photo, video], .slide(sample.slides[0].id)) && view.perform(add))
        await editor.worker?.value
        let placed = editor.project
        precondition(placed.slides[0].clips.count == 4 && placed.slides[0].clips.last?.url == photo)
        precondition(placed.slides[1].clips.first?.url == video && placed.slides[2] == sample.slides[1])
        view.thumbnail = placed.slides[0]
        precondition(view.fileDestination(board)?.action == .full)
        editor.undo()
        precondition(editor.project == sample)
        editor.redo()
        precondition(editor.project == placed)

        var project = Project(settings: Settings(minimum: 2, maximum: 2), order: .manual)
        let clips = (0..<9).map { i in
            var clip = sample.media[i % sample.media.count]
            clip.id = UUID()
            return clip
        }
        project.slides = clips.map { Slide(clips: [$0]) }
        project.setIntro(Intro())
        project.music = sample.music
        editor.edit(focus: 3) { $0 = project }

        // Ordinary edits leave unrelated slides intact, even with a minimum of two.
        editor.remove(.slide(project.slides[4].id))
        precondition(editor.project.slides.dropFirst(4) == project.slides.dropFirst(5))
        editor.undo()
        precondition(editor.move(clips[3].id, into: project.slides[3].id))
        precondition(editor.slide?.clips == [clips[2], clips[3]])
        precondition(editor.project.slides.dropFirst(4) == project.slides.dropFirst(5))
        editor.undo()
        precondition(editor.dropFiles([photo], at: .slide(project.slides[4].id)))
        await editor.worker?.value
        precondition(editor.selection == 4 && editor.slide?.clips.last?.url == photo)
        precondition(editor.project.slides.dropFirst(5) == project.slides.dropFirst(5))
        editor.undo()
        precondition(editor.project == project && editor.selection == 3)

        let cases: [(Editor.Rearrangement, Int)] = [(.all, 1), (.fromCurrent, 3), (.afterCurrent, 4)]
        for (scope, first) in cases {
            editor.rearrange(scope)
            let result = editor.project
            precondition(result.slides.prefix(first) == project.slides.prefix(first))
            precondition(result.slides[first].clips == Array(clips[(first-1)...first]))
            precondition(result.media == clips && result.music == project.music && result.order == project.order)
            precondition(editor.selection == (scope == .all ? 0 : 3))
            editor.undo()
            precondition(editor.project == project && editor.selection == 3)
            editor.redo()
            precondition(editor.project == result)
            editor.undo()
        }
        editor.select(project.slides.count - 1)
        editor.rearrange(.afterCurrent)
        precondition(editor.project == project && editor.canRedo)
        editor.select(0)
        editor.rearrange(.fromCurrent)
        precondition(editor.project.slides[0] == project.slides[0] && editor.project.media == clips)
        editor.undo()
        print("Finder drops, manual rearrangement scopes and undo OK")
    }

    @MainActor static func checkLayouts(_ sample: Project) {
        let editor = Editor(recovery: URL(fileURLWithPath: ".build/layout-draft.bettermemory"))
        for (count, choices) in [(2, 2), (3, 5), (4, 9)] {
            let slide = Slide(clips: Array(sample.media.prefix(count)))
            let project = Project(slides: [slide, sample.slides.last!])
            editor.edit(focus: 0) { $0 = project }
            precondition(slide.options.count == choices)
            for i in 1..<choices {
                editor.chooseLayout(i, for: slide.id)
                precondition(editor.slide?.frames == slide.options[i].rects)
                precondition(editor.project.media == project.media && editor.project.slides.last == project.slides.last)
                editor.undo()
                precondition(editor.project == project)
                editor.redo()
                precondition(editor.slide?.layout == i)
                editor.undo()
            }
            editor.chooseLayout(choices, for: slide.id)
            editor.chooseLayout(1, for: project.slides.last!.id)
            precondition(editor.project == project)
            editor.chooseLayout(nil, for: slide.id)
            precondition(slide.options[editor.slide!.layout].loss == slide.options.map(\.loss).min())
        }
        print("All 2, 5 and 9 layout choices, auto layout and undo OK")
    }

    @MainActor static func checkStylesAndMusic(_ sample: Project) async throws {
        let dir = URL(fileURLWithPath: ".build", isDirectory: true).absoluteURL
        let editor = Editor(recovery: dir.appending(path: "styles-draft.bettermemory"))
        editor.edit { $0 = sample }
        let tracks = LibraryTrack.all
        precondition(Set(tracks.map(\.id)).count == 10 && tracks.count == 10)
        for track in tracks {
            let song = try await Media.song(track.url)
            precondition(abs(song.duration - track.duration) < 0.1)
            precondition(track.license.absoluteString == "https://creativecommons.org/publicdomain/zero/1.0/")
        }
        let audition = Audition()
        audition.toggle(tracks[0])
        precondition(audition.playing)
        audition.seek(20)
        audition.toggle(tracks[0])
        precondition(!audition.playing && abs(audition.time - 20) < 1)
        audition.toggle(tracks[1])
        precondition(audition.playing && audition.track?.id == tracks[1].id && audition.time < 1)
        audition.stop()
        precondition(audition.track == nil && !audition.playing && editor.project == sample)
        editor.addTrack(tracks[0])
        editor.undo()
        precondition(editor.project == sample)
        editor.redo()
        let song = editor.project.music.last!
        editor.trimSong(song.id, \.trimStart, seconds: 12)
        let before = editor.project
        for style in MemoryStyle.allCases {
            editor.edit { $0.settings.style = style }
            let p = editor.project
            precondition(p.slides == before.slides && p.music == before.music)
            precondition(Timeline(p).duration == Timeline(before).duration)
            let renderer = Renderer(p, width: 640)
            _ = try await renderer.preview(0, single: 0)
            let next = renderer.timeline.entries[1]
            _ = try await renderer.preview(next.start + next.overlap * 0.45)
            editor.undo()
            precondition(editor.project == before)
        }
        var p = before
        p.settings.style = .stack
        p.music = [p.music.last!]
        for paper in Paper.allCases {
            p.settings.backdrop = .preset(paper)
            _ = try await Renderer(p, width: 320).preview(0)
        }
        p.settings.backdrop = .image(p.media[0].url)
        let data = try JSONEncoder().encode(p)
        precondition(!String(decoding: data, as: UTF8.self).contains("calm.m4a"))
        let url = dir.appending(path: "styles.bettermemory")
        try data.write(to: url)
        let read = try Project.read(url)
        precondition(read == p && read.music[0].url == tracks[0].url)
        if appLocale.identifier == "de" {
            try await Movie.write(read, to: dir.appending(path: "styles.mp4"), width: 640) { _ in }
        }
        print("Five styles, eight backgrounds, custom photo, ten tracks, audition, undo & portable playlist OK")
    }

    @MainActor static func main() async throws {
        let app = NSApplication.shared
        setbuf(stdout, nil)
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        let language = UserDefaults.standard.string(forKey: "TestLanguage")!
        let english = language == "en"
        precondition(Bundle.main.preferredLocalizations.first == language)
        precondition(L(Panel.bookends.rawValue) == (english ? "Start & End" : "Anfang & Ende"))
        precondition(L(MediaOrder.oldest.rawValue) == (english ? "Oldest first" : "Älteste zuerst"))
        precondition(L("Slide %ld von %ld", 1, 2) == (english ? "Slide 1 of 2" : "Slide 1 von 2"))
        precondition(Intro().text == (english ? "My Memory" : "Mein Memory"))
        print("Testing", language)
        let editor = Editor(recovery: URL(fileURLWithPath: ".build/draft.bettermemory"))
        let p = try Project.read(URL(fileURLWithPath: ".build/film.bettermemory"))
        try await checkPlacement(p)
        checkLayouts(p)
        try await checkStylesAndMusic(p)
        let win = NSWindow(contentRect: NSRect(x: 0,y: 0,width: 1150,height: 800),styleMask: [.titled,.resizable], backing: .buffered,defer: false)
        win.appearance = NSAppearance(named: .darkAqua)
        let view = NSHostingView(rootView: StudioContent(editor:editor).tint(.honey))
        win.contentView = view
        win.orderBack(nil)
        func snapshot(_ name: String) async throws {
            try await Task.sleep(nanoseconds: 400_000_000)
            let rect = view.bounds
            let bitmap = view.bitmapImageRepForCachingDisplay(in:rect)!
            view.cacheDisplay(in:rect,to:bitmap)
            try bitmap.representation(using:.png,properties:[:])!.write(to: URL(fileURLWithPath: ".build/" + language + "-" + name + ".png"))
        }
        try await snapshot("welcome")
        let file = URL(fileURLWithPath: ".build/film.bettermemory")
        precondition(editor.dropFiles([file]))
        precondition(editor.project == p && editor.file == file && !editor.dirty)
        let track = p.music[0]
        editor.trimSong(track.id, \.trimStart, seconds: 0)
        editor.trimSong(track.id, \.trimEnd, seconds: .nan)
        precondition(!editor.dirty && !editor.canUndo)
        editor.trimSong(track.id, \.trimStart, seconds: 0.2)
        editor.trimSong(track.id, \.trimEnd, seconds: track.duration)
        precondition(abs(editor.project.music[0].playable - 0.1) < 0.001)
        editor.undo()
        editor.undo()
        precondition(!editor.dirty && !editor.canUndo)
        func keyView(_ view: NSView) -> SlideKeys.KeyView? {
            if let keys = view as? SlideKeys.KeyView { return keys }
            for child in view.subviews {
                if let keys = keyView(child) { return keys }
            }
            return nil
        }
        let keys = keyView(view)!
        func key(_ code: UInt16, repeating: Bool = false, flags: NSEvent.ModifierFlags = []) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                timestamp: 0, windowNumber: win.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "",
                isARepeat: repeating, keyCode: code)!
        }
        precondition(keys.handle(key(124)) && editor.selection == 1)
        precondition(keys.handle(key(123)) && editor.selection == 0)
        precondition(keys.handle(key(123)) && editor.selection == 0)
        let field = NSTextView(frame: .zero)
        view.addSubview(field)
        precondition(win.makeFirstResponder(field))
        precondition(!keys.handle(key(124)) && editor.selection == 0)
        precondition(!keys.handle(key(51)) && !keys.handle(key(117)) && editor.project == p)
        win.makeFirstResponder(nil)
        field.removeFromSuperview()
        editor.chooseClip(p.media[0].id)
        precondition(!keys.handle(key(51, flags: .command)) && editor.project == p)
        precondition(keys.handle(key(51)) && editor.slide?.clips == Array(p.slides[0].clips.dropFirst()))
        precondition(keys.handle(key(51, repeating: true)) && editor.project.slides.count == 3)
        editor.undo()
        precondition(editor.project == p)
        precondition(keys.handle(key(51)) && editor.project.slides == Array(p.slides.dropFirst()))
        editor.undo()
        editor.select(1)
        editor.chooseClip(p.slides[1].clips[0].id)
        precondition(keys.handle(key(117)) && editor.project.slides == [p.slides[0], p.slides[2]])
        editor.undo()
        precondition(editor.project == p)
        print("Backspace, forward delete and text input OK")
        editor.open(new: true)
        precondition(editor.dropFiles([p.media[0].url, p.media[3].url, p.music[0].url]))
        await editor.worker?.value
        precondition(editor.project.media.count == 2 && editor.project.music.count == 1)
        editor.undo()
        precondition(editor.empty && editor.project.music.isEmpty)
        precondition(editor.dropFiles([URL(fileURLWithPath: ".build/fixtures")]))
        await editor.worker?.value
        precondition(editor.project.media.count == 1000)
        editor.undo()
        editor.edit { $0 = p }
        editor.select(1)
        editor.setCount(1, minimum: false)
        precondition(editor.project.slides.count == p.media.count)
        editor.undo()
        precondition(editor.project == p && editor.selection == 1)
        editor.setCount(3, minimum: true)
        editor.undo()
        precondition(editor.project == p)
        editor.rearrange(.all)
        let regrouped = editor.project
        precondition(regrouped != p)
        editor.undo()
        precondition(editor.project == p && editor.selection == 1)
        editor.redo()
        precondition(editor.project == regrouped)
        editor.undo()
        editor.select(0)
        editor.displayMonths(true)
        try await snapshot("month")
        editor.undo()
        try await snapshot("ui")
        func swaps(_ v: NSView) -> [SwapView] {
            if let swap = v as? SwapView { return [swap] }
            return v.subviews.flatMap(swaps)
        }
        func visibleSwaps() -> [SwapView] {
            swaps(view).filter { !$0.isHiddenOrHasHiddenAncestor && !$0.visibleRect.isEmpty }
        }
        let targets = visibleSwaps()
        print("Swap targets", targets.count)
        let gaps = targets.filter { $0.gap != nil }
        precondition(gaps.compactMap(\.gap).sorted() == [0, 1, 2, 3])
        precondition(targets.count - gaps.count == 6)
        for v in targets {
            let pt = view.superview!.convert(NSPoint(x: v.bounds.midX, y: v.bounds.midY), from: v)
            precondition(view.hitTest(pt) === v, "Drag surface is blocked: \(v.name), \(String(describing: view.hitTest(pt)))")
        }
        let gap = gaps.first { $0.gap == 1 }!
        let middle = NSPoint(x: gap.bounds.midX, y: gap.bounds.midY)
        let photoSource = SwapItem.clip(p.media[0].id)
        editor.dragSource = photoSource
        try await snapshot("gaps")
        let drop = gap.destination(for: photoSource, at: middle, modifiers: [])!
        precondition(drop.action == .insert(1) && drop.source == photoSource)
        precondition(gap.perform(drop))
        editor.dragSource = nil
        precondition(editor.project.slides.count == 4 && editor.slide?.clips == [p.media[0]])
        precondition(editor.selection == 1 && editor.project.slides[0].clips.count == 2)
        precondition(editor.project.slides[2] == p.slides[1] && editor.project.slides[3] == p.slides[2])
        precondition(editor.project.order == .manual && editor.selectedClip == p.media[0].id)
        let inserted = editor.project
        try await snapshot("inserted")
        editor.undo()
        precondition(editor.project == p)
        editor.redo()
        precondition(editor.project == inserted)
        editor.undo()
        try await snapshot("restored")
        let restored = visibleSwaps()
        let end = restored.first { $0.gap == 3 }!
        let video = p.slides[1].clips[0]
        precondition(video.video && video.start > 0 && video.length != nil)
        let videoDrop = end.destination(for: .clip(video.id), at: middle, modifiers: [])!
        precondition(end.destination(for: .slide(p.slides[1].id), at: middle, modifiers: [])?.action == videoDrop.action)
        let slideSource = SwapItem.slide(p.slides[0].id)
        let between = restored.first { $0.gap == 2 }!
        editor.dragSource = slideSource
        try await snapshot("slide-gaps")
        let relocate = between.destination(for: slideSource, at: middle, modifiers: [])!
        precondition(relocate.action == .insert(2) && between.perform(relocate))
        editor.dragSource = nil
        precondition(editor.project.slides == [p.slides[1], p.slides[0], p.slides[2]])
        precondition(editor.selection == 1 && editor.selectedClip == nil && editor.project.order == .manual)
        editor.undo()
        precondition(editor.project == p)
        editor.redo()
        precondition(editor.slide == p.slides[0] && editor.selection == 1)
        editor.undo()
        precondition(editor.project == p)
        precondition(end.perform(videoDrop))
        precondition(editor.selection == 2 && editor.slide == p.slides[1] && editor.slide?.clips == [video])
        editor.undo()
        precondition(editor.project == p)
        let thumb = restored.first(where: { $0.thumbnail?.id == p.slides[0].id })!
        for (c, box) in zip(p.slides[0].clips, p.slides[0].frames) {
            let at = NSPoint(x: box.midX * 8, y: box.midY * 8)
            precondition(thumb.target(for: .clip(p.media.last!.id), at: at)?.0 == .clip(c.id))
        }
        let outside = SwapItem.clip(p.media.last!.id)
        let point = NSPoint(x: 10, y: 10)
        precondition(thumb.destination(for: outside, at: point, modifiers: [])?.action == .swap(.clip(p.media[0].id)))
        precondition(thumb.destination(for: outside, at: point, modifiers: .command)?.action == .add(p.slides[0].id))
        precondition(thumb.destination(for: .clip(p.media[0].id), at: point, modifiers: .command) == nil)
        precondition(thumb.destination(for: outside, at: point, modifiers: .control)?.action == .swap(.clip(p.media[0].id)))
        let single = SwapItem.slide(p.slides.last!.id)
        let addLast = thumb.destination(for: single, at: point, modifiers: .command)!
        precondition(addLast.source == outside && addLast.action == .add(p.slides[0].id))
        precondition(thumb.perform(addLast))
        precondition(editor.project.slides[0].clips.last == p.media.last!)
        precondition(!editor.project.slides.contains { $0.id == single.id })
        precondition(editor.project.slides.count == 2 && editor.project.slides[0].clips.count == 4)
        try await snapshot("filled")
        let full = visibleSwaps().first(where: { $0.thumbnail?.id == p.slides[0].id })!
        precondition(full.destination(for: .clip(p.media[3].id), at: point, modifiers: .command)?.action == .full)
        precondition(!editor.move(p.media[3].id, into: p.slides[0].id))
        editor.undo()
        precondition(editor.project == p)
        editor.edit { $0.settings.maximum = 1 }
        precondition(editor.move(p.media[3].id, into: p.slides[2].id))
        precondition(editor.selection == 1 && editor.slide?.id == p.slides[2].id)
        precondition(editor.slide?.clips.last == video && editor.project.slides.count == 2)
        editor.undo()
        editor.undo()
        precondition(editor.project == p)
        precondition(editor.exchange(.clip(p.media[0].id), .clip(p.media[1].id)))
        precondition(editor.project.media[0] == p.media[1])
        editor.undo()
        precondition(editor.exchange(.slide(p.slides[0].id), .slide(p.slides[2].id)))
        precondition(editor.project.slides[0] == p.slides[2])
        editor.undo()
        editor.edit(focus: 0) { $0.setIntro(Intro(text: "Sommer\nam Meer")) }
        editor.tab = .bookends
        win.setContentSize(NSSize(width: 940, height: 640))
        try await snapshot("intro")
        precondition(editor.project.intro?.text == "Sommer\nam Meer")
        win.setContentSize(NSSize(width: 1150, height: 800))
        precondition(visibleSwaps().filter { $0.thumbnail != nil }.count == 3)
        editor.undo()
        editor.tab = .memory
        try await snapshot("ui")
        editor.chooseClip(p.media[0].id)
        try await snapshot("layout")
        editor.select(p.slides.count - 1)
        editor.tab = .bookends
        try await snapshot("ending")
        let frame = editor.preview.frame
        let position = editor.preview.position
        editor.setFade(\.tail, seconds: 2, maximum: 10)
        editor.setFade(\.picture, seconds: .nan, maximum: 120)
        editor.setFade(\.picture, seconds: .infinity, maximum: 120)
        editor.seek(.nan)
        precondition(editor.project.settings.transitions.picture == p.settings.transitions.picture)
        for i in 0...80 {
            editor.setFade(\.picture, seconds: Double(i) / 10, maximum: 120)
            if i % 4 == 0 { try await Task.sleep(nanoseconds: 12_000_000) }
            precondition(editor.selection == p.slides.count - 1 && editor.preview.position == position)
            precondition(editor.preview.frame === frame && editor.timeline.duration.isFinite)
        }
        precondition(editor.timeline.ending.total == 10)
        try await snapshot("long-ending")
        editor.undo()
        precondition(editor.project.settings.transitions.picture == p.settings.transitions.picture)
        editor.undo()
        precondition(editor.project == p)
        editor.tab = .slide
        editor.select(0)
        let photo = editor.preview.frame
        editor.select(1)
        editor.chooseClip(p.slides[1].clips[0].id)
        try await snapshot("video")
        precondition(editor.preview.frame != nil && editor.preview.frame !== photo)
        editor.tab = .music
        try await snapshot("music")
        let tracks = visibleSwaps().filter { $0.item?.isSong == true }
        precondition(tracks.count == p.music.count)
        let first = SwapItem.song(p.music[0].id)
        let second = SwapItem.song(p.music[1].id)
        let row = tracks.first { $0.item == second }!
        let reorder = row.destination(for: first, at: point, modifiers: [])!
        precondition(reorder.action == .reorder(second.id, after: true))
        precondition(row.destination(for: .clip(p.media[0].id), at: point, modifiers: []) == nil)
        precondition(row.perform(reorder))
        precondition(editor.project.music == Array(p.music.reversed()))
        editor.undo()
        precondition(editor.project == p)
        editor.edit { $0.music += [Song(url: p.music[0].url, duration: 10, trimStart: 2, trimEnd: 1)] }
        let third = editor.project.music[2]
        precondition(editor.moveSong(third.id, relativeTo: first.id, after: false))
        precondition(editor.project.music == [third] + p.music && editor.project.music[0].playable == 7)
        editor.undo()
        editor.undo()
        precondition(editor.project == p)
        print("Playlist reordering, trim preservation and undo OK")
        let source = SwapItem.clip(p.slides[0].clips[0].id)
        let target = SwapItem.clip(p.slides[1].clips[0].id)
        precondition(editor.exchange(source, target))
        precondition(editor.project.media[0].video)
        editor.undo()
        precondition(editor.project == p)
        editor.redo()
        precondition(editor.project.media[0].video)
        editor.undo()
        editor.select(0)
        editor.play()
        try await Task.sleep(nanoseconds: 1_000_000_000)
        precondition(editor.playing && editor.preview.position > 0.1)
        editor.pause()
        precondition(editor.dropFiles([p.music[0].url, p.music[1].url]))
        await editor.worker?.value
        precondition(editor.project.music.count == 4)
        editor.undo()
        editor.add([URL(fileURLWithPath: ".build/fixtures")], as: .visual)
        await editor.worker?.value
        precondition(editor.project.media.count == 1005)
        editor.undo()
        precondition(editor.project == p)
        print("Passed UI checks")
    }
}
