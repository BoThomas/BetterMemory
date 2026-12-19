import SwiftUI
@main struct UITest {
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
        precondition(Intro().text == (english ? "My Movie" : "Mein Film"))
        print("Testing", language)
        let editor = Editor(recovery: URL(fileURLWithPath: ".build/draft.bettermemory"))
        let p = try Project.read(URL(fileURLWithPath: ".build/film.bettermemory"))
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
        func keyView(_ view: NSView) -> SlideKeys.KeyView? {
            if let keys = view as? SlideKeys.KeyView { return keys }
            for child in view.subviews {
                if let keys = keyView(child) { return keys }
            }
            return nil
        }
        let keys = keyView(view)!
        func arrow(_ code: UInt16) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.function, .numericPad],
                timestamp: 0, windowNumber: win.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "",
                isARepeat: false, keyCode: code)!
        }
        precondition(keys.handle(arrow(124)) && editor.selection == 1)
        precondition(keys.handle(arrow(123)) && editor.selection == 0)
        precondition(keys.handle(arrow(123)) && editor.selection == 0)
        let field = NSTextView(frame: .zero)
        view.addSubview(field)
        precondition(win.makeFirstResponder(field))
        precondition(!keys.handle(arrow(124)) && editor.selection == 0)
        win.makeFirstResponder(nil)
        field.removeFromSuperview()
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
        editor.rearrange()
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
        precondition(drop.action == .insert(p.media[0].id, 1))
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
        precondition(end.destination(for: .slide(p.slides[0].id), at: middle, modifiers: []) == nil)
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
        precondition(thumb.destination(for: outside, at: point, modifiers: .control)?.action == .add(p.slides[0].id))
        precondition(thumb.destination(for: .clip(p.media[0].id), at: point, modifiers: .control) == nil)
        let single = SwapItem.slide(p.slides.last!.id)
        let addLast = thumb.destination(for: single, at: point, modifiers: .control)!
        precondition(addLast.source == outside && addLast.action == .add(p.slides[0].id))
        precondition(thumb.perform(addLast))
        precondition(editor.project.slides[0].clips.last == p.media.last!)
        precondition(!editor.project.slides.contains { $0.id == single.id })
        precondition(editor.project.slides.count == 2 && editor.project.slides[0].clips.count == 4)
        try await snapshot("filled")
        let full = visibleSwaps().first(where: { $0.thumbnail?.id == p.slides[0].id })!
        precondition(full.destination(for: .clip(p.media[3].id), at: point, modifiers: .control)?.action == .full)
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
        editor.tab = .film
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
