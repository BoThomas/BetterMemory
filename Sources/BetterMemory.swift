import SwiftUI

final class Delegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct BetterMemory: App {
    @NSApplicationDelegateAdaptor(Delegate.self) var delegate
    @StateObject private var editor = Editor()

    var body: some Scene {
        Window("BetterMemory", id: "studio") {
            Studio(editor: editor)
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

struct Studio: View {
    @ObservedObject var editor: Editor

    var body: some View {
        Group {
            if editor.empty && editor.project.music.isEmpty { Welcome(editor: editor) }
            else { Workspace(editor: editor) }
        }
        .frame(minWidth: 940, minHeight: 640)
        .preferredColorScheme(.dark)
        .tint(.honey)
        .navigationTitle(editor.empty ? "BetterMemory" : editor.title)
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button { editor.open() } label: { Label("Projekt öffnen", systemImage: "doc") }.help("Projekt öffnen (⌘O)")
                Button { editor.save() } label: { Label("Sichern", systemImage: "square.and.arrow.down") }.help("Projekt sichern (⌘S)")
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
                    Text(editor.progress, format: .percent).monospacedDigit()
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
            if editor.project.music.isEmpty {
                Label("Ohne Musik wird der Film stumm exportiert.", systemImage: "speaker.slash")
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
