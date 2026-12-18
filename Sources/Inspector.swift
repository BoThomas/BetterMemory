import SwiftUI

struct SectionTitle: View {
    var text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.system(size: 11, weight: .semibold)).tracking(0.9).textCase(.uppercase).foregroundStyle(.secondary)
    }
}

struct Seconds: View {
    let name: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 0.1
    var body: some View {
        HStack {
            Text(name)
            Spacer()
            TextField(name, value: $value, format: .number.precision(.fractionLength(0...2)))
                .labelsHidden().multilineTextAlignment(.trailing).frame(width: 64)
            Text("s").foregroundStyle(.secondary)
            Stepper(name, value: $value, in: range, step: step).labelsHidden()
        }
    }
}

struct FilmOptions: View {
    @ObservedObject var editor: Editor

    func setting(_ path: WritableKeyPath<Settings, Double>, _ range: ClosedRange<Double>) -> Binding<Double> {
        Binding(get: { editor.project.settings[keyPath: path] }, set: { v in
            editor.edit(String(describing: path)) { $0.settings[keyPath: path] = min(range.upperBound, max(range.lowerBound, v)) }
        })
    }

    func count(_ lower: Bool) -> Binding<Int> {
        Binding(get: { lower ? editor.project.settings.minimum : editor.project.settings.maximum }, set: { v in
            editor.edit(focus: 0) { project in
                if lower {
                    project.settings.minimum = v
                    project.settings.maximum = max(v, project.settings.maximum)
                } else {
                    project.settings.maximum = v
                    project.settings.minimum = min(v, project.settings.minimum)
                }
                project.arrange(project.media)
            }
        })
    }

    var body: some View {
        SectionTitle("Medien pro Slide")
        ForEach([true, false], id: \.self) { lower in
            HStack {
                Text(lower ? "Mindestens" : "Höchstens").frame(width: 84, alignment: .leading)
                Picker("", selection: count(lower)) {
                    ForEach(1...4, id: \.self) { Text("\($0)").tag($0) }
                }.pickerStyle(.segmented).labelsHidden()
            }
        }
        Text("Änderungen gruppieren den Film neu. Für eine feste Anzahl wähle zweimal denselben Wert.")
            .font(.callout).foregroundStyle(.secondary)
        Button { editor.edit(focus: 0) { $0.arrange($0.media, shuffleLayouts: true) } } label: {
            Label("Neu anordnen", systemImage: "rectangle.3.group")
                .frame(maxWidth: .infinity)
        }.controlSize(.large)
        Divider().padding(.vertical, 3)
        SectionTitle("Dauer")
        Seconds(name: "Foto-Slide", value: setting(\.still, 0.5...120), range: 0.5...120, step: 0.5)
        Seconds(name: "Video", value: setting(\.video, 0.1...3600), range: 0.1...3600, step: 0.5)
        Seconds(name: "Überblendung", value: setting(\.dissolve, 0...3), range: 0...3)
        Divider().padding(.vertical, 3)
        SectionTitle("Bildwirkung")
        HStack {
            Text("Sanfter Zoom")
            Spacer()
            Text(editor.project.settings.zoom, format: .percent.precision(.fractionLength(0))).foregroundStyle(.secondary)
        }
        Slider(value: setting(\.zoom, 0...0.2), in: 0...0.2, step: 0.01)
        HStack {
            Text("Bildabstand")
            Spacer()
            Text(editor.project.settings.gap, format: .percent.precision(.fractionLength(1))).foregroundStyle(.secondary)
        }
        Slider(value: setting(\.gap, 0...0.02), in: 0...0.02, step: 0.001)
    }
}

struct VideoOptions: View {
    @ObservedObject var editor: Editor
    let clip: Clip
    var maxStart: Double { max(0, (clip.duration ?? 0) - 0.1) }
    var remaining: Double { (clip.duration ?? 0) - clip.start }
    func update(_ key: String, _ change: (inout Clip) -> Void) {
        let i = editor.selection
        editor.edit("\(clip.id)\(key)") { p in
            guard p.slides.indices.contains(i), let j = p.slides[i].clips.firstIndex(where: { $0.id == clip.id }) else { return }
            change(&p.slides[i].clips[j])
        }
    }
    var start: Binding<Double> {
        Binding(get: { clip.start }, set: { v in
            update("start") { $0.start = min(maxStart, max(0, v)) }
        })
    }
    var length: Binding<Double> {
        Binding(get: { clip.seconds(editor.project.settings) }, set: { v in
            update("length") { $0.length = min(remaining, max(0.1, v)) }
        })
    }
    var body: some View {
        Divider()
        SectionTitle("Videoausschnitt")
        Seconds(name: "Start", value: start, range: 0...maxStart)
        if maxStart > 0 { Slider(value: start, in: 0...maxStart) }
        Toggle("Eigene Länge", isOn: Binding(get: { clip.length != nil }, set: { enabled in
            update("override") { $0.length = enabled ? clip.seconds(editor.project.settings) : nil }
        })).toggleStyle(.switch).controlSize(.small)
        Seconds(name: "Länge", value: length, range: min(0.1, remaining)...remaining).disabled(clip.length == nil)
        Text("Ende bei \(timestamp(clip.start + length.wrappedValue)) von \(timestamp(clip.duration ?? 0))")
            .font(.callout).foregroundStyle(.secondary)
        Button { editor.select(editor.selection); editor.play() } label: {
            Label("Ab hier abspielen", systemImage: "play.fill")
        }
    }
}

struct SlideOptions: View {
    @ObservedObject var editor: Editor
    var body: some View {
        if let slide = editor.slide {
            HStack {
                SectionTitle("Slide \(editor.selection + 1)")
                Spacer()
                Text(String(format: "%.1f s", slide.duration(editor.project.settings))).foregroundStyle(.secondary)
            }
            if slide.clips.count > 1 {
                Button {
                    editor.edit { $0.slides[editor.selection].layout = (slide.layout % slide.options.count + 1) % slide.options.count }
                } label: {
                    Label("Layout wechseln", systemImage: "rectangle.split.2x2").frame(maxWidth: .infinity)
                }.controlSize(.large)
            }
            ForEach(slide.clips) { clip in
                let selected = clip.id == (editor.selectedClip ?? slide.clips.first?.id)
                HStack(spacing: 8) {
                    Thumbnail(clip: clip).frame(width: 48, height: 44).clipShape(RoundedRectangle(cornerRadius: 4))
                    Text(clip.url.lastPathComponent).lineLimit(1).truncationMode(.middle).help(clip.url.path)
                    Spacer(minLength: 0)
                    Button { editor.swap(clip.id, at: editor.selection) } label: { Image(systemName: "arrow.left.arrow.right") }
                        .help("Mit einem anderen Bild oder Video tauschen")
                    Button { editor.edit { $0.remove(clip.id) } } label: { Image(systemName: "trash") }.help("Aus dem Film entfernen")
                }.padding(7).background(selected ? Color.honey.opacity(0.13) : Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                 .contentShape(Rectangle()).onTapGesture { editor.chooseClip(clip.id) }
            }
            if let clip = slide.clips.first(where: { $0.id == editor.selectedClip }) ?? slide.clips.first, clip.video {
                VideoOptions(editor: editor, clip: clip)
            }
            Divider()
            Text("Tauschen funktioniert auch zwischen Slides. Die Originaldateien bleiben erhalten.")
                .font(.callout).foregroundStyle(.secondary)
        } else { Text("Wähle zuerst deine Medien.") }
    }
}

struct MusicOptions: View {
    @ObservedObject var editor: Editor
    var body: some View {
        SectionTitle("Wiedergabeliste")
        Button { editor.importFiles(music: true) } label: {
            Label("Musik hinzufügen", systemImage: "plus").frame(maxWidth: .infinity)
        }.controlSize(.large)
        ForEach(Array(editor.project.music.enumerated()), id: \.element.id) { index, song in
            HStack(spacing: 7) {
                Text("\(index+1)").monospacedDigit().foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 4) {
                    Text(song.url.deletingPathExtension().lastPathComponent).lineLimit(2).help(song.url.path)
                    Text(timestamp(song.duration)).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Button { editor.edit { $0.music.swapAt(index, index-1) } } label: { Image(systemName: "chevron.up") }
                    .disabled(index == 0).help("Nach oben")
                Button { editor.edit { $0.music.swapAt(index, index+1) } } label: { Image(systemName: "chevron.down") }
                    .disabled(index + 1 == editor.project.music.count).help("Nach unten")
                Button { editor.edit { $0.music.remove(at: index) } } label: { Image(systemName: "xmark") }
                    .help("Titel entfernen")
            }.controlSize(.small).padding(.vertical, 3)
            Divider()
        }
        Label("Die Liste beginnt nach dem letzten Titel von vorn. Die Musik blendet am Filmende aus. Videoton bleibt stumm.", systemImage: "repeat")
            .font(.callout).foregroundStyle(.secondary)
    }
}

struct Inspector: View {
    @ObservedObject var editor: Editor
    var body: some View {
        VStack(spacing: 0) {
            Picker("Einstellungen", selection: $editor.tab) {
                ForEach(Panel.allCases, id: \.self) { panel in Text(panel.rawValue).tag(panel) }
            }.labelsHidden().pickerStyle(.segmented).padding(18)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch editor.tab {
                    case .film: FilmOptions(editor: editor)
                    case .slide: SlideOptions(editor: editor)
                    case .music: MusicOptions(editor: editor)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 18).padding(.bottom, 24)
            }.id(editor.tab)
        }
    }
}
