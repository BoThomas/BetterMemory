import SwiftUI
@main struct UITest {
    @MainActor static func main() async throws {
        let app = NSApplication.shared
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
        let photo = editor.preview.frame
        editor.chooseSlide(1)
        editor.chooseClip(p.slides[1].clips[0].id)
        try await snapshot("video")
        precondition(editor.preview.frame != nil && editor.preview.frame !== photo)
        editor.tab = .music
        try await snapshot("music")
        editor.swap(p.slides[0].clips[0].id,at:0)
        editor.chooseSlide(1)
        editor.chooseClip(p.slides[1].clips[0].id)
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
        editor.add([URL(fileURLWithPath: ".build/fixtures")], music: false)
        await editor.worker?.value
        precondition(editor.project.media.count == 1005)
        editor.undo()
        precondition(editor.project == p)
        print("Passed UI checks")
    }
}
