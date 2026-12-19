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

struct FadeSeconds: View {
    @ObservedObject var editor: Editor
    let name: String
    let key: WritableKeyPath<FadeSettings, Double>
    let maximum: Double
    var slider = false

    var body: some View {
        let value = Binding(
            get: { editor.project.settings.transitions[keyPath: key] },
            set: { editor.setFade(key, seconds: $0, maximum: maximum) })
        VStack(spacing: 4) {
            Seconds(name: name, value: value, range: 0...maximum)
            if slider {
                Slider(value: Binding(get: { value.wrappedValue }, set: {
                    value.wrappedValue = ($0 * 10).rounded() / 10
                }), in: 0...maximum)
                    .accessibilityLabel(name)
            }
        }
    }
}

struct IntroOptions: View {
    @ObservedObject var editor: Editor

    func field<T>(_ path: WritableKeyPath<Intro, T>) -> Binding<T> {
        Binding(get: { (editor.project.intro ?? Intro())[keyPath: path] }, set: { value in
            editor.edit(String(describing: path), focus: 0) { project in
                guard var intro = project.intro else { return }
                intro[keyPath: path] = value
                intro.duration = min(120, max(0.5, intro.duration))
                project.setIntro(intro)
            }
        })
    }

    var body: some View {
        Toggle(L("Titelfolie"), isOn: Binding(get: { editor.project.intro != nil }, set: { enabled in
            editor.edit(focus: 0) { $0.setIntro(enabled ? Intro() : nil) }
        })).toggleStyle(.switch).controlSize(.small)
        if editor.project.intro != nil {
            TextEditor(text: field(\.text))
                .font(.body).scrollContentBackground(.hidden).padding(6)
                .frame(height: 62)
                .background(Color.desk, in: RoundedRectangle(cornerRadius: 7))
                .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(.white.opacity(0.16)) }
                .accessibilityLabel(L("Filmtitel"))
            Toggle(L("Erstes Bild als Hintergrund"), isOn: field(\.photo))
            Seconds(name: L("Titeldauer"), value: field(\.duration), range: 0.5...120, step: 0.5)
        }
    }
}

struct BookendsButton: View {
    @ObservedObject var editor: Editor

    var body: some View {
        Button { editor.tab = .bookends } label: {
            Label(L("Anfang & Ende"), systemImage: "slider.horizontal.3")
                .frame(maxWidth: .infinity)
        }.controlSize(.large)
    }
}

// Keep the controls outside the inspector scroll view. Changing a fade or
// previewing another slide must not resize a document during AppKit scrolling.
struct BookendsOptions: View {
    @ObservedObject var editor: Editor

    private func seconds(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2))) + " s"
    }

    var body: some View {
        let ending = editor.timeline.ending
        let music = !editor.project.music.isEmpty
        VStack(alignment: .leading, spacing: 10) {
            IntroOptions(editor: editor)
            Divider()
            SectionTitle(L("Filmende"))
            FadeSeconds(editor: editor, name: L("Bild ausblenden"), key: \.picture, maximum: 120, slider: true)
            FadeSeconds(editor: editor, name: L("Musiknachlauf"), key: \.tail, maximum: 10, slider: true)
                .disabled(!music || editor.project.settings.transitions.picture == 0)
            Divider()
            if let last = editor.timeline.entries.last, let slide = editor.project.slides.last {
                let fades = editor.project.settings.transitions
                if last.duration > slide.duration(editor.project.settings) {
                    Text(L("Letzte Slide auf %@ verlängert.", seconds(last.duration)))
                        .font(.callout).foregroundStyle(.secondary)
                } else if ending.picture > 0 && (ending.picture < fades.picture || (music && ending.tail < fades.tail)) {
                    Text(L("Auf die letzte Slide gekürzt. Blende %@, Musiknachlauf %@.",
                           seconds(ending.picture), seconds(ending.tail)))
                        .font(.callout).foregroundStyle(.secondary)
                }
                Button {
                    editor.seek(max(0, editor.timeline.duration - ending.total - 1.5))
                    editor.play()
                } label: {
                    Label(L("Filmende ansehen"), systemImage: "play.fill").frame(maxWidth: .infinity)
                }.controlSize(.large)
            }
            Spacer(minLength: 0)
        }.padding(.horizontal, 18)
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
            editor.setCount(v, minimum: lower)
        })
    }

    var body: some View {
        SectionTitle(L("Reihenfolge"))
        Picker(L("Sortieren"), selection: Binding(get: { editor.project.order ?? .manual }, set: editor.sort)) {
            ForEach(MediaOrder.allCases, id: \.self) { Text(L($0.rawValue)).tag($0) }
        }.labelsHidden().frame(maxWidth: .infinity)
        if editor.project.order == .random {
            Button(L("Noch einmal mischen")) { editor.sort(.random) }
        }
        Toggle(L("Monatswechsel einblenden"), isOn: Binding(
            get: { editor.project.showMonths == true }, set: editor.displayMonths
        )).toggleStyle(.switch).controlSize(.small)
            .help(L("Monat und Jahr zu Beginn und bei jedem Monatswechsel oben rechts zeigen"))
        Divider()
        SectionTitle(L("Medien pro Slide"))
        ForEach([true, false], id: \.self) { lower in
            HStack {
                Text(lower ? L("Mindestens") : L("Höchstens")).frame(width: 84, alignment: .leading)
                Picker("", selection: count(lower)) {
                    ForEach(1...4, id: \.self) { Text("\($0)").tag($0) }
                }.pickerStyle(.segmented).labelsHidden()
            }
        }
        Text(L("Die Werte gelten für die automatische Gruppierung. Manuell kannst du bis zu vier Medien platzieren."))
            .font(.callout).foregroundStyle(.secondary)
        Button { editor.rearrange() } label: {
            Label(L("Neu anordnen"), systemImage: "rectangle.3.group")
                .frame(maxWidth: .infinity)
        }.controlSize(.large)
        Divider().padding(.vertical, 3)
        SectionTitle(L("Dauer"))
        Seconds(name: L("Foto-Slide"), value: setting(\.still, 0.5...120), range: 0.5...120, step: 0.5)
        Seconds(name: L("Video"), value: setting(\.video, 0.1...3600), range: 0.1...3600, step: 0.5)
        Seconds(name: L("Überblendung"), value: setting(\.dissolve, 0...3), range: 0...3)
        Divider().padding(.vertical, 3)
        BookendsButton(editor: editor)
        Divider().padding(.vertical, 3)
        SectionTitle(L("Bildwirkung"))
        HStack {
            Text(L("Sanfter Zoom"))
            Spacer()
            Text(editor.project.settings.zoom, format: .percent.precision(.fractionLength(0))).foregroundStyle(.secondary)
        }
        Slider(value: setting(\.zoom, 0...0.2), in: 0...0.2, step: 0.01)
        HStack {
            Text(L("Bildabstand"))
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
        SectionTitle(L("Videoausschnitt"))
        Seconds(name: L("Start"), value: start, range: 0...maxStart)
        if maxStart > 0 { Slider(value: start, in: 0...maxStart) }
        Toggle(L("Eigene Länge"), isOn: Binding(get: { clip.length != nil }, set: { enabled in
            update("override") { $0.length = enabled ? clip.seconds(editor.project.settings) : nil }
        })).toggleStyle(.switch).controlSize(.small)
        Seconds(name: L("Länge"), value: length, range: min(0.1, remaining)...remaining).disabled(clip.length == nil)
        Text(L("Ende bei %@ von %@", timestamp(clip.start + length.wrappedValue), timestamp(clip.duration ?? 0)))
            .font(.callout).foregroundStyle(.secondary)
        Button { editor.select(editor.selection); editor.play() } label: {
            Label(L("Ab hier abspielen"), systemImage: "play.fill")
        }
    }
}

struct SlideOptions: View {
    @ObservedObject var editor: Editor
    var body: some View {
        if editor.slide?.intro != nil {
            BookendsButton(editor: editor)
        } else if let slide = editor.slide {
            HStack {
                SectionTitle("Slide \(editor.selection + 1)")
                Spacer()
                Text(String(format: "%.1f s", locale: Locale.current, editor.timeline.entries[editor.selection].duration)).foregroundStyle(.secondary)
            }
            if slide.clips.count > 1 {
                HStack {
                    Button {
                        editor.edit { $0.slides[editor.selection].layout = (slide.layout % slide.options.count + 1) % slide.options.count }
                    } label: { Label(L("Layout wechseln"), systemImage: "rectangle.split.2x2") }
                    Button(L("Autolayout")) {
                        editor.edit { $0.slides[editor.selection].autoLayout() }
                    }.help(L("Layout mit dem geringsten Bildbeschnitt wählen"))
                }
            }
            ForEach(slide.clips) { clip in
                let selected = clip.id == (editor.selectedClip ?? slide.clips.first?.id)
                HStack(spacing: 8) {
                    HStack {
                        Image(systemName: "line.3.horizontal").foregroundStyle(.secondary)
                        Thumbnail(clip: clip).frame(width: 48, height: 44).clipShape(RoundedRectangle(cornerRadius: 4))
                        Text(clip.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 0)
                    }.overlay { SwapSurface(editor: editor, item: .clip(clip.id), name: clip.url.lastPathComponent) }
                    Button { editor.edit { $0.remove(clip.id) } } label: { Image(systemName: "trash") }.help(L("Aus dem Film entfernen"))
                }.padding(7).background(selected ? Color.honey.opacity(0.13) : Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))

            }
            if let clip = slide.clips.first(where: { $0.id == editor.selectedClip }) ?? slide.clips.first, clip.video {
                VideoOptions(editor: editor, clip: clip)
            }
            Divider()
            Text(L("Für eine eigene Slide ziehe das Foto oder Video auf das Plus zwischen zwei Slides. Auf einer Slide tauschst du es aus oder fügst es mit ⌃ Ctrl hinzu."))
                .font(.callout).foregroundStyle(.secondary)
        } else { Text(L("Wähle zuerst deine Medien.")) }
        if editor.slide?.intro == nil && !editor.empty && editor.selection == editor.project.slides.count - 1 {
            Divider()
            BookendsButton(editor: editor)
        }
    }
}

struct SongRow: View {
    @ObservedObject var editor: Editor
    let song: Song
    let index: Int

    func trim(_ key: WritableKeyPath<Song, Double?>) -> Binding<Double> {
        Binding(get: { song[keyPath: key] ?? 0 }, set: { value in
            editor.edit("\(song.id)\(key)") { project in
                guard let i = project.music.firstIndex(where: { $0.id == song.id }) else { return }
                let current = project.music[i]
                let limit = current.playable + (current[keyPath: key] ?? 0) - 0.1
                project.music[i][keyPath: key] = max(0, min(limit, value))
            }
        })
    }
    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                Text("\(index+1)").monospacedDigit().foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 3) {
                    Text(song.url.deletingPathExtension().lastPathComponent).lineLimit(2).help(song.url.path)
                    Text(L("%@ von %@", timestamp(song.playable), timestamp(song.duration))).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Button { editor.edit { $0.music.swapAt(index, index-1) } } label: { Image(systemName: "chevron.up") }
                    .disabled(index == 0).help(L("Nach oben"))
                Button { editor.edit { $0.music.swapAt(index, index+1) } } label: { Image(systemName: "chevron.down") }
                    .disabled(index + 1 == editor.project.music.count).help(L("Nach unten"))
                Button { editor.edit { $0.music.remove(at: index) } } label: { Image(systemName: "xmark") }
                    .help(L("Titel entfernen"))
            }.controlSize(.small)
            DisclosureGroup(L("Titel kürzen")) {
                VStack(spacing: 8) {
                    Seconds(name: L("Vorne kürzen"), value: trim(\.trimStart),
                            range: 0...max(0, song.duration - (song.trimEnd ?? 0) - 0.1))
                    Seconds(name: L("Hinten kürzen"), value: trim(\.trimEnd),
                            range: 0...max(0, song.duration - (song.trimStart ?? 0) - 0.1))
                }.padding(.top, 6)
            }
        }
    }
}

struct MusicOptions: View {
    @ObservedObject var editor: Editor
    var body: some View {
        SectionTitle(L("Wiedergabeliste"))
        Button { editor.importFiles(music: true) } label: {
            Label(L("Musik hinzufügen"), systemImage: "plus").frame(maxWidth: .infinity)
        }.controlSize(.large)
        FadeSeconds(editor: editor, name: L("Titel überblenden"), key: \.crossfade, maximum: 60)
        Text(L("Ziehe Musik aus dem Finder ins Fenster. Die Überblendung gilt auch für Wiederholungen und dauert höchstens die Hälfte des kürzeren Titels."))
            .font(.callout).foregroundStyle(.secondary)
        ForEach(Array(editor.project.music.enumerated()), id: \.element.id) { index, song in
            SongRow(editor: editor, song: song, index: index)
            Divider()
        }
        SectionTitle(L("Videoton"))
        Toggle(L("Originalton ein- und ausblenden"), isOn: Binding(get: { editor.project.videoAudio == true }, set: { on in
            editor.edit { $0.videoAudio = on }
        })).toggleStyle(.switch).controlSize(.small)
        if editor.project.videoAudio == true {
            Toggle(L("Lautstärke angleichen"), isOn: Binding(get: { editor.project.normalize != false }, set: { on in
                editor.edit { $0.normalize = on }
            }))
            HStack {
                Text(L("Musik bei Videoton"))
                Spacer()
                Text(editor.project.duck ?? 0.25, format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: Binding(get: { editor.project.duck ?? 0.25 }, set: { value in
                editor.edit("duck") { $0.duck = value }
            }), in: 0...1, step: 0.05)
        }
    }
}

struct Inspector: View {
    @ObservedObject var editor: Editor
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                ForEach(Panel.allCases, id: \.self) { panel in
                    let selected = editor.tab == panel
                    Button { editor.tab = panel } label: {
                        Text(L(panel.rawValue))
                            .font(.system(size: 12, weight: .medium)).lineLimit(1)
                            .padding(.horizontal, 6).frame(maxWidth: .infinity, minHeight: 26)
                            .fixedSize(horizontal: panel == .bookends, vertical: false)
                            .background(.white.opacity(selected ? 0.16 : 0), in: RoundedRectangle(cornerRadius: 6))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(3).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
            .accessibilityElement(children: .contain).accessibilityLabel(L("Einstellungen"))
            .padding(.horizontal, 12).padding(.vertical, 13)
            if editor.tab == .bookends {
                BookendsOptions(editor: editor)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        switch editor.tab {
                        case .film: FilmOptions(editor: editor)
                        case .slide: SlideOptions(editor: editor)
                        case .music: MusicOptions(editor: editor)
                        case .bookends: EmptyView()
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 18).padding(.bottom, 24)
                }.id(editor.tab)
            }
        }
    }
}
