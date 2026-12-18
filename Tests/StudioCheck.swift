import SwiftUI
@main struct UITest {
    @MainActor static func main() async throws {
        let app = NSApplication.shared
        setbuf(stdout, nil)
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        let editor = Editor(recovery: URL(fileURLWithPath: ".build/draft.bettermemory"))
        let p = try Project.read(URL(fileURLWithPath: ".build/film.bettermemory"))
        editor.edit { $0 = p }
        let win = NSWindow(contentRect: NSRect(x: 0,y: 0,width: 1150,height: 800),styleMask: [.titled,.resizable], backing: .buffered,defer: false)
        win.appearance = NSAppearance(named: .darkAqua)
        let view = NSHostingView(rootView: Workspace(editor:editor).tint(.honey))
        win.contentView = view
        win.orderBack(nil)
        func snapshot(_ name: String) async throws {
            try await Task.sleep(nanoseconds: 400_000_000)
            let rect = view.bounds
            let bitmap = view.bitmapImageRepForCachingDisplay(in:rect)!
            view.cacheDisplay(in:rect,to:bitmap)
            try bitmap.representation(using:.png,properties:[:])!.write(to: URL(fileURLWithPath: ".build/" + name + ".png"))
        }
        try await snapshot("ui")
        func swaps(_ v: NSView) -> [SwapView] {
            if let swap = v as? SwapView { return [swap] }
            return v.subviews.flatMap(swaps)
        }
        let targets = swaps(view)
        print("Swap targets", targets.count)
        precondition(targets.count == 6)
        for v in targets {
            let pt = view.superview!.convert(NSPoint(x: v.bounds.midX, y: v.bounds.midY), from: v)
            precondition(view.hitTest(pt) === v, "Drag surface is blocked: \(v.name), \(String(describing: view.hitTest(pt)))")
        }
        let thumb = targets.first(where: { $0.thumbnail?.id == p.slides[0].id })!
        for (c, box) in zip(p.slides[0].clips, p.slides[0].frames) {
            let at = NSPoint(x: box.midX * 8, y: box.midY * 8)
            precondition(thumb.target(for: .clip(p.media.last!.id), at: at)?.0 == .clip(c.id))
        }
        precondition(editor.exchange(.clip(p.media[0].id), .clip(p.media[1].id)))
        precondition(editor.project.media[0] == p.media[1])
        editor.undo()
        precondition(editor.exchange(.slide(p.slides[0].id), .slide(p.slides[2].id)))
        precondition(editor.project.slides[0] == p.slides[2])
        editor.undo()
        editor.edit(focus: 0) { $0.setIntro(Intro(text: "Sommer am Meer")) }
        try await snapshot("intro")
        precondition(swaps(view).filter { $0.thumbnail != nil }.count == 3)
        editor.undo()
        try await snapshot("ui")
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
        precondition(editor.dropMusic([p.music[0].url, p.music[1].url]))
        await editor.worker?.value
        precondition(editor.project.music.count == 4)
        editor.undo()
        editor.add([URL(fileURLWithPath: ".build/fixtures")], music: false)
        await editor.worker?.value
        precondition(editor.project.media.count == 1005)
        editor.undo()
        precondition(editor.project == p)
        print("Passed UI checks")
    }
}
