import SwiftUI

@MainActor
final class Delegate: NSObject, NSApplicationDelegate {
    weak var editor: Editor?
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        editor?.confirmClose() == false ? .terminateCancel : .terminateNow
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

// Forward window lifecycle events to SwiftUI, intercepting only the close decision.
struct CloseGuard: NSViewRepresentable {
    let editor: Editor
    final class Proxy: NSObject, NSWindowDelegate {
        var previous: NSWindowDelegate?
        weak var editor: Editor?
        override func responds(to selector: Selector!) -> Bool {
            super.responds(to: selector) || previous?.responds(to: selector) == true
        }
        override func forwardingTarget(for selector: Selector!) -> Any? { previous }
        func windowShouldClose(_ sender: NSWindow) -> Bool {
            guard editor?.confirmClose() != false else { return false }
            return previous?.windowShouldClose?(sender) ?? true
        }
    }
    func makeCoordinator() -> Proxy { Proxy() }
    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ view: NSView, context: Context) {
        let proxy = context.coordinator
        proxy.editor = editor
        DispatchQueue.main.async {
            guard let window = view.window, window.delegate !== proxy else { return }
            proxy.previous = window.delegate
            window.delegate = proxy
        }
    }
}

@main
struct BetterMemory: App {
    @NSApplicationDelegateAdaptor(Delegate.self) var delegate
    @StateObject private var editor = Editor()

    var body: some Scene {
        Window("BetterMemory", id: "studio") {
            Studio(editor: editor)
                .onAppear { delegate.editor = editor }
                .background(CloseGuard(editor: editor))
                .onOpenURL { editor.open(url: $0) }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                    editor.persistDraft()
                }
        }
        .defaultSize(width: 1210, height: 810)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Neuer Film") { editor.open(new: true) }.keyboardShortcut("n")
                Button("Projekt öffnen …") { editor.open() }.keyboardShortcut("o")
                Button("Letzten Entwurf laden") { editor.open(draft: true) }.disabled(!editor.hasDraft)
                Divider()
                Button("Ordner hinzufügen …") { editor.importFiles(folder: true) }.keyboardShortcut("i")
                Button("Medien hinzufügen …") { editor.importFiles() }.keyboardShortcut("i", modifiers: [.command, .shift])
                Button("Musik hinzufügen …") { editor.importFiles(music: true) }.keyboardShortcut("m", modifiers: [.command, .shift])
            }
            CommandGroup(replacing: .saveItem) {
                Button("Projekt sichern") { editor.save() }.keyboardShortcut("s")
                Button("Projekt sichern unter …") { editor.save(as: true) }.keyboardShortcut("s", modifiers: [.command, .shift])
                Divider()
                Button("Film exportieren …") { editor.pause(); editor.showingExport = true }
                    .keyboardShortcut("e").disabled(editor.empty || editor.busy)
            }
            CommandGroup(replacing: .undoRedo) {
                Button("Rückgängig") { editor.undo() }.keyboardShortcut("z").disabled(!editor.canUndo)
                Button("Wiederholen") { editor.redo() }.keyboardShortcut("z", modifiers: [.command, .shift]).disabled(!editor.canRedo)
            }
        }
    }
}

private struct SaveIcon: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addLines([CGPoint(x: 2, y: 1), CGPoint(x: 13, y: 1), CGPoint(x: 17, y: 5), CGPoint(x: 17, y: 16),
                       CGPoint(x: 16, y: 17), CGPoint(x: 2, y: 17), CGPoint(x: 1, y: 16),
                       CGPoint(x: 1, y: 2), CGPoint(x: 2, y: 1)])
        path.addRect(CGRect(x: 5, y: 1, width: 7, height: 5))
        path.addRect(CGRect(x: 4, y: 10, width: 10, height: 7))
        return path.applying(CGAffineTransform(scaleX: rect.width / 18, y: rect.height / 18))
    }
}

struct Studio: View {
    @ObservedObject var editor: Editor

    var body: some View {
        StudioContent(editor: editor)
        .preferredColorScheme(.dark)
        .tint(.honey)
        .navigationTitle(editor.empty ? "BetterMemory" : editor.title)
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button { editor.open() } label: { Label("Projekt öffnen", systemImage: "folder") }.help("Projekt öffnen (⌘O)")
                Button { editor.save() } label: {
                    Label {
                        Text("Projekt sichern")
                    } icon: {
                        SaveIcon().stroke(style: StrokeStyle(lineWidth: 1.5, lineJoin: .round)).frame(width: 17, height: 17)
                    }
                }.help("Projekt sichern (⌘S)")
            }
            ToolbarItemGroup {
                Button { editor.undo() } label: { Label("Rückgängig", systemImage: "arrow.uturn.backward") }.disabled(!editor.canUndo).help("Rückgängig (⌘Z)")
                Button { editor.redo() } label: { Label("Wiederholen", systemImage: "arrow.uturn.forward") }.disabled(!editor.canRedo).help("Wiederholen (⇧⌘Z)")
            }
            ToolbarItem {
                Menu {
                    Button("Ordner hinzufügen …") { editor.importFiles(folder: true) }
                    Button("Fotos und Videos …") { editor.importFiles() }
                    Button("Musik …") { editor.importFiles(music: true) }
                } label: { Label("Hinzufügen", systemImage: "plus") }
                .help("Medien hinzufügen")
            }
            ToolbarItem {
                Button { editor.pause(); editor.showingExport = true } label: {
                    Label("Film exportieren", systemImage: "square.and.arrow.up").labelStyle(.titleAndIcon)
                }.disabled(editor.empty)
            }
        }
        .sheet(isPresented: $editor.showingExport) { ExportOptions(editor: editor) }
        .sheet(isPresented: Binding(get: { editor.busy }, set: { _ in })) {
            VStack(alignment: .leading, spacing: 16) {
                Text(editor.operation ?? "").font(.headline)
                ProgressView(value: editor.progress)
                HStack {
                    Text(editor.progress, format: .percent.precision(.fractionLength(0))).monospacedDigit()
                    Spacer()
                    Button("Abbrechen") { editor.worker?.cancel() }.keyboardShortcut(.cancelAction)
                }
            }.padding(24).frame(width: 380).interactiveDismissDisabled()
        }
        .alert("BetterMemory", isPresented: Binding(get: { editor.message != nil }, set: { _ in editor.message = nil })) {
            Button("OK") { editor.message = nil }
        } message: { Text(editor.message ?? "") }
        .alert("Film exportiert", isPresented: Binding(get: { editor.exported != nil }, set: { _ in editor.exported = nil })) {
            Button("Im Finder zeigen") {
                if let url = editor.exported { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            }
            Button("Fertig", role: .cancel) {}
        } message: { Text(editor.exported?.lastPathComponent ?? "") }
    }
}

struct ExportOptions: View {
    @ObservedObject var editor: Editor
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Film exportieren").font(.title2.bold())
            Picker("Auflösung", selection: $editor.width) {
                Text("Full HD  ·  1920 × 1080").tag(1920)
                Text("4K  ·  3840 × 2160").tag(3840)
            }.pickerStyle(.radioGroup)
            Text("MP4  ·  H.264  ·  30 fps  ·  \(timestamp(editor.timeline.duration))").foregroundStyle(.secondary)
            if !editor.project.hasSound {
                Label("Dieser Film wird ohne Ton exportiert.", systemImage: "speaker.slash")
            }
            HStack {
                Spacer()
                Button("Abbrechen") { editor.showingExport = false }.keyboardShortcut(.cancelAction)
                Button("Speicherort wählen …") {
                    editor.showingExport = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { editor.export() }
                }.keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width: 410)
    }
}
