import SwiftUI

extension Color {
    static let honey = Color(red: 1, green: 0.74, blue: 0.40)
    static let desk = Color(red: 0.085, green: 0.085, blue: 0.10)
    static let panel = Color(red: 0.125, green: 0.126, blue: 0.146)
}

private struct WelcomeButton: ButtonStyle {
    let primary: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(primary ? Color.desk : Color.white)
            .padding(.horizontal, 17).frame(height: 36)
            .background(primary ? Color.honey : Color.white.opacity(0.13), in: Capsule())
            .opacity(configuration.isPressed ? 0.78 : 1)
    }
}

// Listen only in the studio window. Preserve native cursor and slider behavior.
struct SlideKeys: NSViewRepresentable {
    let editor: Editor

    final class KeyView: NSView {
        weak var editor: Editor?
        private var monitor: Any?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                self?.handle(event) == true ? nil : event
            }
        }

        func handle(_ event: NSEvent) -> Bool {
            guard let window, event.window === window, window.attachedSheet == nil,
                  !(window.firstResponder is NSText), !(window.firstResponder is NSSlider),
                  event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty,
                  let editor, !editor.busy, !editor.empty, editor.dragSource == nil,
                  editor.message == nil, !editor.showingExport, !editor.showingLibrary else { return false }
            if event.keyCode == 51 || event.keyCode == 117 {
                guard !editor.playing, let slide = editor.slide else { return false }
                if !event.isARepeat {
                    editor.remove(editor.selectedClip.map(SwapItem.clip) ?? .slide(slide.id))
                }
                return true
            }
            guard event.keyCode == 123 || event.keyCode == 124 else { return false }
            let index = editor.selection + (event.keyCode == 123 ? -1 : 1)
            if editor.project.slides.indices.contains(index) { editor.select(index) }
            return true
        }
    }

    func makeNSView(context: Context) -> KeyView { KeyView(frame: .zero) }
    func updateNSView(_ view: KeyView, context: Context) { view.editor = editor }
}

struct StudioContent: View {
    final class DropState: ObservableObject { @Published var targeted = false }
    @StateObject private var drop = DropState()
    @ObservedObject var editor: Editor

    var body: some View {
        Group {
            if editor.empty && editor.project.music.isEmpty { Welcome(editor: editor) }
            else { Workspace(editor: editor) }
        }
        .frame(minWidth: 940, minHeight: 640)
        .contentShape(Rectangle())
        .background(SlideKeys(editor: editor))
        .dropDestination(for: URL.self) { urls, _ in editor.dropFiles(urls) } isTargeted: { drop.targeted = $0 }
        .overlay {
            if drop.targeted {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.honey.opacity(0.10))
                    .strokeBorder(Color.honey, style: StrokeStyle(lineWidth: 3, dash: [9, 5]))
                    .padding(9)
                    .overlay {
                        Label(L("Zum Öffnen oder Hinzufügen loslassen"), systemImage: "arrow.down.circle.fill")
                            .font(.headline).foregroundStyle(Color.desk).padding(14).background(Color.honey, in: Capsule())
                    }
                    .allowsHitTesting(false)
            }
        }
    }
}

struct Welcome: View {
    @ObservedObject var editor: Editor
    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 116, height: 116)
            Text("BetterMemory").font(.system(size: 36, weight: .semibold, design: .rounded))
            Text(L("Ziehe Fotos, Videos, Ordner oder ein BetterMemory-Projekt hierher."))
                .foregroundStyle(.secondary).font(.title3)
            HStack(spacing: 12) {
                Button { editor.importFiles(folder: true) } label: { Label(L("Ordner wählen"), systemImage: "folder") }
                    .buttonStyle(WelcomeButton(primary: true))
                Button { editor.importFiles() } label: { Label(L("Dateien wählen"), systemImage: "photo.on.rectangle") }
                    .buttonStyle(WelcomeButton(primary: false))
            }.padding(.top, 10)
            HStack(spacing: 18) {
                Button(L("Projekt öffnen …")) { editor.open() }
                if editor.hasDraft {
                    Button(L("Entwurf laden")) { editor.open(draft: true) }
                }
            }.buttonStyle(.plain).foregroundStyle(Color.honey)
            Spacer()
            Label(L("Alle Medien bleiben auf deinem Mac."), systemImage: "lock")
                .font(.callout).foregroundStyle(.secondary).padding(.bottom, 28)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
         .background(RadialGradient(colors: [Color(red: 0.21, green: 0.18, blue: 0.20), .desk], center: .center, startRadius: 0, endRadius: 500))
    }
}

struct Thumbnail: View {
    final class Model: ObservableObject { @Published var image: CGImage? }
    let clip: Clip
    @StateObject private var model = Model()
    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black.opacity(0.5)
                if let image = model.image {
                    Image(decorative: image, scale: 1).resizable().scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height).clipped()
                } else { Image(systemName: "photo").foregroundStyle(.tertiary) }
                if clip.video {
                    Image(systemName: "play.fill").font(.caption2).padding(5).background(.black.opacity(0.6), in: Circle())
                }
            }
        }
        .task(id: clip) { model.image = try? await Media.thumbnail(clip, size: 300) }
    }
}

struct SlideThumb: View {
    let slide: Slide
    var presentation: SlidePresentation
    var cover: Clip?
    var custom: CGImage?
    var body: some View {
        GeometryReader { geo in
            if let intro = slide.intro {
                ZStack {
                    Color.desk
                    if intro.photo, let cover { Thumbnail(clip: cover).opacity(0.52) }
                    Text(intro.text).font(.caption.bold()).lineLimit(3).multilineTextAlignment(.center).padding(5)
                }
            }
            if slide.intro == nil {
                Miniature(presentation: presentation, slide: slide, custom: custom) { i in
                    Thumbnail(clip: slide.clips[i])
                }
            }
        }
    }
}

struct Filmstrip: View {
    @StateObject private var backgroundImage = Thumbnail.Model()
    @ObservedObject var editor: Editor
    var body: some View {
        let cover = editor.project.intro?.photo == true ? editor.project.media.first(where: { !$0.video }) ?? editor.project.media.first : nil
        let slides = editor.project.slides
        let entries = editor.timeline.entries
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(Array(slides.enumerated()), id: \.element.id) { index, slide in
                        let highlight = editor.selection == index
                        VStack(spacing: 7) {
                            SlideThumb(slide: slide, presentation: editor.presentation, cover: cover, custom: backgroundImage.image).frame(width: 128, height: 72)
                                .clipShape(RoundedRectangle(cornerRadius: 5))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 7)
                                        .stroke(highlight ? Color.honey : .clear, lineWidth: 2)
                                        .padding(-3)
                                }
                                .overlay {
                                    if slide.intro == nil {
                                        SwapSurface(editor: editor, item: .slide(slide.id), thumbnail: slide, name: "Slide \(index+1)")
                                    } else {
                                        Color.clear.contentShape(Rectangle()).onTapGesture { editor.select(index); editor.tab = .bookends }
                                    }
                                }
                            HStack {
                                Text(slide.intro == nil ? "\(index+1)" : L("Titel")).fontWeight(.semibold)
                                Spacer()
                                Text(String(format: "%.1f s", locale: Locale.current, entries[index].duration))
                            }.font(.caption.monospacedDigit()).foregroundStyle(highlight ? Color.honey : Color.secondary)
                        }.frame(width: 128).contentShape(Rectangle()).id(slide.id)
                        .onTapGesture { editor.select(index) }
                        .padding(.leading, slide.intro == nil ? 24 : 0)
                        .overlay(alignment: .leading) {
                            if slide.intro == nil {
                                SlideGap(editor: editor, index: index).frame(width: 24)
                            }
                        }
                    }
                    SlideGap(editor: editor, index: editor.project.slides.count).frame(width: 24, height: 96)
                }.padding(.horizontal, 10).padding(.vertical, 12)
            }
            .onChange(of: editor.selection) { _, value in
                if editor.project.slides.indices.contains(value) {
                    // A seek can cross hundreds of slides or jump straight to the ending.
                    var transaction = Transaction(animation: nil)
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        reader.scrollTo(editor.project.slides[value].id, anchor: .center)
                    }
                }
            }
        }.frame(height: 126)
        .task(id: editor.project.settings.activeBackground) {
            backgroundImage.image = nil
            guard let url = editor.project.settings.activeBackground else { return }
            let image = try? await Media.thumbnail(Clip(url: url, aspect: 1), size: 300)
            if !Task.isCancelled { backgroundImage.image = image }
        }
    }
}

struct CanvasView: View {
    @ObservedObject var editor: Editor
    @ObservedObject var preview: Playback
    var body: some View {
        ZStack {
            Color.black
            if let image = preview.frame {
                Image(decorative: image, scale: 1).resizable()
            } else if let failure = preview.failure {
                Label(failure, systemImage: "exclamationmark.triangle").padding()
            } else { ProgressView() }
            if preview.preparing {
                HStack {
                    ProgressView().controlSize(.small)
                    Text(L("Ton wird vorbereitet …"))
                }.padding(12).background(.black.opacity(0.75), in: Capsule())
            }
            if !editor.playing, let slide = editor.slide {
                GeometryReader { geo in
                    let frames = editor.presentation.placements(for: slide)
                    ForEach(Array(slide.clips.enumerated()), id: \.element.id) { i, clip in
                        let rect = frames[i].card
                        let selected = editor.selectedClip == clip.id
                        Rectangle().fill(Color.clear)
                            .overlay { Rectangle().strokeBorder(selected ? Color.honey : .clear, lineWidth: 3) }
                            .contentShape(Rectangle())
                            .frame(width: rect.width / 16 * geo.size.width, height: rect.height / 9 * geo.size.height)
                            .overlay { SwapSurface(editor: editor, item: .clip(clip.id), name: clip.url.lastPathComponent) }
                            .rotationEffect(.degrees(frames[i].degrees))
                            .position(x: rect.midX / 16 * geo.size.width, y: rect.midY / 9 * geo.size.height)
                    }
                }
            }
        }
        .aspectRatio(16/9, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .shadow(color: .black.opacity(0.3), radius: 16, y: 6)
        .padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct Transport: View {
    @ObservedObject var editor: Editor
    @ObservedObject var preview: Playback
    var body: some View {
        HStack(spacing: 14) {
            Button { editor.select(editor.selection - 1) } label: { Image(systemName: "backward.end.fill") }
                .disabled(editor.selection == 0).help(L("Vorherige Slide (←)"))
            Button { editor.play() } label: {
                Image(systemName: editor.playing ? "pause.fill" : "play.fill")
                    .foregroundStyle(.black).frame(width: 34, height: 34).background(Color.honey, in: Circle())
            }.keyboardShortcut(.space, modifiers: []).help(L("Wiedergabe / Pause"))
            Button { editor.select(editor.selection + 1) } label: { Image(systemName: "forward.end.fill") }
                .disabled(editor.selection + 1 >= editor.project.slides.count).help(L("Nächste Slide (→)"))
            Text(timestamp(preview.position)).monospacedDigit()
            Slider(value: Binding(get: { min(preview.position, editor.timeline.duration) },
                                  set: { editor.seek($0) }), in: 0...max(0.01, editor.timeline.duration))
            Text(timestamp(editor.timeline.duration)).monospacedDigit().foregroundStyle(.secondary)
        }.padding(.horizontal, 24).padding(.bottom, 16).buttonStyle(.plain)
    }
}

struct Workspace: View {
    @ObservedObject var editor: Editor
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    if editor.empty { Welcome(editor: editor) }
                    else {
                        CanvasView(editor: editor, preview: editor.preview)
                        Transport(editor: editor, preview: editor.preview)
                    }
                }.background(Color.desk)
                Divider()
                Inspector(editor: editor).frame(width: 302).background(Color.panel)
            }
            if !editor.empty {
                Divider()
                HStack {
                    if let source = editor.dragSource, !source.isSong {
                        if source.isSlide {
                            Label(L("Zwischen Slides verschieben · Auf einer Slide tauschen"),
                                  systemImage: "arrow.left.arrow.right").foregroundStyle(Color.honey)
                            if editor.draggedClip(source) != nil {
                                Text(L("· ⌘ zum Hinzufügen")).foregroundStyle(Color.honey)
                            }
                        } else {
                            Label(L("⌘ halten zum Hinzufügen · Zwischen Slides ablegen für eine neue Slide"),
                                  systemImage: "hand.draw").foregroundStyle(Color.honey)
                        }
                    } else {
                        Text(L("Slide %ld von %ld", editor.selection + 1, editor.project.slides.count)).fontWeight(.medium)
                        Text(editor.project.media.count == 1 ? L("·  1 Medium") : L("·  %ld Medien", editor.project.media.count)).foregroundStyle(.secondary)
                        InfoButton(title: L("Zeitleiste"), details: L("Zeitleiste erklären"))
                    }
                    Spacer()
                    Button { editor.tab = .music; if editor.project.music.isEmpty { editor.browseMusic() } } label: {
                        Label(editor.project.music.isEmpty ? L("Musik hinzufügen") : (editor.project.music.count == 1 ? L("1 Titel") : L("%ld Titel", editor.project.music.count)), systemImage: "music.note")
                    }
                    Button { if let slide = editor.slide { editor.remove(.slide(slide.id)) } } label: {
                        Image(systemName: "trash")
                    }.help(L("Slide aus dem Memory entfernen"))
                }.padding(.horizontal, 20).padding(.top, 12)
                Filmstrip(editor: editor)
            }
        }.background(Color.panel)
    }
}
