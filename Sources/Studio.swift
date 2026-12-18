import SwiftUI

extension Color {
    static let honey = Color(red: 1, green: 0.74, blue: 0.40)
    static let desk = Color(red: 0.085, green: 0.085, blue: 0.10)
    static let panel = Color(red: 0.125, green: 0.126, blue: 0.146)
}

struct Welcome: View {
    @ObservedObject var editor: Editor
    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 116, height: 116)
            Text("BetterMemory").font(.system(size: 36, weight: .semibold, design: .rounded))
            Text("Wähle deine Fotos und Videos. Die Slides entstehen automatisch.")
                .foregroundStyle(.secondary).font(.title3)
            HStack(spacing: 12) {
                Button { editor.importFiles(folder: true) } label: { Label("Ordner wählen", systemImage: "folder") }
                    .buttonStyle(.borderedProminent).tint(.honey).foregroundStyle(.black)
                Button { editor.importFiles() } label: { Label("Dateien wählen", systemImage: "photo.on.rectangle") }
            }.controlSize(.large).padding(.top, 10)
            HStack(spacing: 18) {
                Button("Projekt öffnen …") { editor.open() }
                if editor.hasDraft {
                    Button("Entwurf laden") { editor.open(draft: true) }
                }
            }.buttonStyle(.link)
            Spacer()
            Label("Alle Medien bleiben auf deinem Mac.", systemImage: "lock")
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
    var body: some View {
        GeometryReader { geo in
            let rects = slide.frames
            let scale = geo.size.width / 16
            ForEach(Array(slide.clips.enumerated()), id: \.element.id) { i, clip in
                let rect = rects[i]
                Thumbnail(clip: clip)
                    .frame(width: rect.width * scale - 1, height: rect.height * scale - 1)
                    .position(x: rect.midX * scale, y: rect.midY * scale)
            }
        }
    }
}

struct Filmstrip: View {
    @ObservedObject var editor: Editor
    var body: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 14) {
                    ForEach(Array(editor.project.slides.enumerated()), id: \.element.id) { index, slide in
                        let highlight = editor.selection == index
                        VStack(spacing: 7) {
                            SlideThumb(slide: slide).frame(width: 128, height: 72)
                                .clipShape(RoundedRectangle(cornerRadius: 5))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 7)
                                        .stroke(editor.pending == slide.id ? Color.white : highlight ? .honey : .clear, lineWidth: 2)
                                        .padding(-3)
                                }
                            HStack {
                                Text("\(index+1)").fontWeight(.semibold)
                                Spacer()
                                Text(String(format: "%.1f s", slide.duration(editor.project.settings)))
                            }.font(.caption.monospacedDigit()).foregroundStyle(highlight ? Color.honey : Color.secondary)
                        }.frame(width: 128).contentShape(Rectangle()).id(index)
                        .onTapGesture { editor.chooseSlide(index) }
                        .draggable(slide.id.uuidString)
                        .dropDestination(for: String.self) { ids, _ in
                            guard let text = ids.first, let id = UUID(uuidString: text),
                                  editor.project.slides.contains(where: { $0.id == id }) else { return false }
                            editor.edit(focus: index) { $0.swap(id, slide.id) }
                            return true
                        }
                        .contextMenu {
                            Button("Slide tauschen") { editor.swap(slide.id, at: index) }
                            Button("Slide entfernen", role: .destructive) { editor.edit(focus: index) { $0.slides.remove(at: index) } }
                        }
                    }
                }.padding(.horizontal, 22).padding(.vertical, 12)
            }
            .onChange(of: editor.selection) { _, value in reader.scrollTo(value, anchor: .center) }
        }.frame(height: 126)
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
            if !editor.playing, let slide = editor.slide {
                GeometryReader { geo in
                    let frames = slide.frames
                    ForEach(Array(slide.clips.enumerated()), id: \.element.id) { i, clip in
                        let rect = frames[i]
                        let selected = editor.selectedClip == clip.id || editor.pending == clip.id
                        Rectangle().fill(Color.clear)
                            .overlay { Rectangle().strokeBorder(selected ? Color.honey : .clear, lineWidth: 3) }
                            .contentShape(Rectangle())
                            .frame(width: rect.width / 16 * geo.size.width, height: rect.height / 9 * geo.size.height)
                            .onTapGesture { editor.chooseClip(clip.id) }
                            .contextMenu {
                                Button("Tauschen …") { editor.swap(clip.id, at: editor.selection) }
                                Button("Aus Film entfernen", role: .destructive) { editor.edit { $0.remove(clip.id) } }
                            }
                            .help(clip.url.lastPathComponent)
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
                .disabled(editor.selection == 0).help("Vorherige Slide")
            Button { editor.play() } label: {
                Image(systemName: editor.playing ? "pause.fill" : "play.fill")
                    .foregroundStyle(.black).frame(width: 34, height: 34).background(Color.honey, in: Circle())
            }.keyboardShortcut(.space, modifiers: []).help("Wiedergabe / Pause")
            Button { editor.select(editor.selection + 1) } label: { Image(systemName: "forward.end.fill") }
                .disabled(editor.selection + 1 >= editor.project.slides.count).help("Nächste Slide")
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
                    if editor.pending != nil {
                        HStack {
                            Text(editor.swappingSlides ? "Ziel-Slide im Filmstreifen wählen" : "Zielbild anklicken. Du kannst vorher die Slide wechseln.")
                            Spacer()
                            Button("Abbrechen") { editor.pending = nil }.keyboardShortcut(.cancelAction)
                        }.padding(12).background(Color.honey.opacity(0.12))
                    }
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
                    Text("Slide \(editor.selection+1) von \(editor.project.slides.count)").fontWeight(.medium)
                    Text("·  \(editor.project.media.count) Medien").foregroundStyle(.secondary)
                    Spacer()
                    Button { editor.tab = .music; if editor.project.music.isEmpty { editor.importFiles(music: true) } } label: {
                        Label(editor.project.music.isEmpty ? "Musik hinzufügen" : "\(editor.project.music.count) Titel", systemImage: "music.note")
                    }
                    Button { editor.swap(editor.project.slides[editor.selection].id, at: editor.selection) } label: {
                        Label("Slide tauschen", systemImage: "arrow.left.arrow.right")
                    }
                    Button { editor.edit { $0.slides.remove(at: editor.selection) } } label: {
                        Image(systemName: "trash")
                    }.help("Slide aus dem Film entfernen")
                }.padding(.horizontal, 20).padding(.top, 12)
                Filmstrip(editor: editor)
            }
        }.background(Color.panel)
    }
}
