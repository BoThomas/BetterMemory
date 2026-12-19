import SwiftUI

private final class PopoverState: ObservableObject {
    @Published var shown = false
}

struct InfoButton: View {
    @StateObject private var presentation = PopoverState()
    let title: String
    let details: String

    var body: some View {
        Button { presentation.shown.toggle() } label: {
            Image(systemName: "info.circle").foregroundStyle(.secondary)
                .frame(width: 20, height: 20).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .help(title)
        .popover(isPresented: $presentation.shown) {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.headline)
                Text(details).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            }.padding(16).frame(width: 300, alignment: .leading)
        }
    }
}

private struct ExplainedCheckbox: View {
    let title: String
    let details: String
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: 4) {
            Toggle(title, isOn: $isOn).toggleStyle(.checkbox)
            Spacer(minLength: 0)
            InfoButton(title: title, details: details)
        }
    }
}

struct SectionTitle: View {
    let text: String
    let info: String?
    init(_ text: String, info: String? = nil) {
        self.text = text
        self.info = info
    }
    var body: some View {
        HStack(spacing: 4) {
            Text(text).font(.system(size: 11, weight: .semibold)).tracking(0.9).textCase(.uppercase).foregroundStyle(.secondary)
            if let info { InfoButton(title: text, details: info) }
        }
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
                .accessibilityLabel(L("Titel des Memorys"))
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
        }.controlSize(.regular)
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
            SectionTitle(L("Anfang"))
            IntroOptions(editor: editor)
            Divider()
            SectionTitle(L("Ende"))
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
                    Label(L("Ende ansehen"), systemImage: "play.fill").frame(maxWidth: .infinity)
                }.controlSize(.regular)
            }
            Spacer(minLength: 0)
        }.padding(.horizontal, 18)
    }
}

struct MemoryOptions: View {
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
        StylePicker(editor: editor)
        Divider()
        HStack {
            SectionTitle(L("Reihenfolge"))
            Spacer()
            Picker(L("Sortieren"), selection: Binding(get: { editor.project.order ?? .manual }, set: editor.sort)) {
                ForEach(MediaOrder.allCases, id: \.self) { Text(L($0.rawValue)).tag($0) }
            }.labelsHidden()
        }
        if editor.project.order == .random {
            Button(L("Noch einmal mischen")) { editor.sort(.random) }
        }
        ExplainedCheckbox(title: L("Monatswechsel einblenden"), details: L("Monatswechsel erklären"),
                          isOn: Binding(get: { editor.project.showMonths == true }, set: editor.displayMonths))
        Divider()
        SectionTitle(L("Medien pro Slide"), info: L("Gruppierung erklären"))
        ForEach([true, false], id: \.self) { lower in
            HStack {
                Text(lower ? L("Mindestens") : L("Höchstens")).frame(width: 84, alignment: .leading)
                Spacer(minLength: 0)
                Picker("", selection: count(lower)) {
                    ForEach(1...4, id: \.self) { Text("\($0)").tag($0) }
                }.pickerStyle(.segmented).labelsHidden()
            }
        }
        Menu {
            Button(L("Alle Slides")) { editor.rearrange(.all) }
            Button(L("Ab aktueller Slide")) { editor.rearrange(.fromCurrent) }
            Button(L("Nach aktueller Slide")) { editor.rearrange(.afterCurrent) }
                .disabled(editor.selection + 1 >= editor.project.slides.count)
        } label: {
            Label(L("Neu anordnen"), systemImage: "rectangle.3.group")
                .frame(maxWidth: .infinity)
        }.disabled(editor.empty || editor.project.slides.last?.intro != nil)
        Divider()
        SectionTitle(L("Dauer"))
        Seconds(name: L("Foto-Slide"), value: setting(\.still, 0.5...120), range: 0.5...120, step: 0.5)
        Seconds(name: L("Video"), value: setting(\.video, 0.1...3600), range: 0.1...3600, step: 0.5)
        Seconds(name: L("Überblendung"), value: setting(\.dissolve, 0...3), range: 0...3)
        let style = editor.project.settings.look
        if style != .slides && style != .stack {
            Divider()
            SectionTitle(L("Bildwirkung"))
            HStack {
                Text(style == .panorama ? L("Schwenk") : L("Sanfter Zoom"))
                Spacer()
                Text(editor.project.settings.movement, format: .percent.precision(.fractionLength(0))).foregroundStyle(.secondary)
            }
            Slider(value: setting(\.movement, 0...0.2), in: 0...0.2, step: 0.01)
        }
        if style == .classic {
            HStack {
                Text(L("Bildabstand"))
                Spacer()
                Text(editor.project.settings.gap, format: .percent.precision(.fractionLength(1))).foregroundStyle(.secondary)
            }
            Slider(value: setting(\.gap, 0...0.02), in: 0...0.02, step: 0.001)
        }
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

private struct LayoutChooser: View {
    @ObservedObject var editor: Editor
    let slide: Slide
    @StateObject private var dropdown = PopoverState()

    var body: some View {
        let options = slide.options
        let current = slide.layout % options.count
        HStack(spacing: 8) {
            HStack(spacing: 2) {
                Button {
                    editor.chooseLayout((current + 1) % options.count, for: slide.id)
                } label: {
                    Text(L("Layout wechseln")).lineLimit(1).frame(maxWidth: .infinity)
                }
                Button { dropdown.shown.toggle() } label: {
                    Image(systemName: dropdown.shown ? "chevron.up" : "chevron.down")
                        .font(.system(size: 10, weight: .semibold)).frame(width: 10, height: 16)
                }
                .help(L("Alle Layouts")).accessibilityLabel(L("Alle Layouts"))
            }
            Button(L("Autolayout")) {
                dropdown.shown = false
                editor.chooseLayout(nil, for: slide.id)
            }.help(L("Layout mit dem geringsten Bildbeschnitt wählen"))
        }
        if dropdown.shown {
            LayoutGrid(slide: slide, presentation: editor.presentation, options: options, current: current) { index in
                dropdown.shown = false
                editor.chooseLayout(index, for: slide.id)
            }
        }
    }
}

private struct LayoutGrid: View {
    // All choices share one thumbnail per clip, including video frames.
    private final class Previews: ObservableObject {
        @Published var images: [UUID: CGImage] = [:]
        @Published var background: CGImage?
        @Published var hovered: Int?
    }
    @StateObject private var previews = Previews()
    let slide: Slide
    let presentation: SlidePresentation
    let options: [Arrangement]
    let current: Int
    let choose: (Int) -> Void

    var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 9), count: min(3, options.count))
        LazyVGrid(columns: columns, spacing: 9) {
            ForEach(options.indices, id: \.self) { index in
                let selected = current == index
                Button { choose(index) } label: {
                    miniature(options[index])
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                        .overlay {
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(selected ? Color.honey : .white.opacity(previews.hovered == index ? 0.75 : 0),
                                        lineWidth: 2).padding(-2)
                        }
                        .overlay(alignment: .bottomTrailing) {
                            if selected {
                                Image(systemName: "checkmark").font(.system(size: 8, weight: .bold))
                                    .foregroundStyle(Color.desk).frame(width: 14, height: 14)
                                    .background(Color.honey, in: Circle()).padding(3)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("Layout %ld von %ld", index + 1, options.count))
                .accessibilityAddTraits(selected ? .isSelected : [])
                .onHover { inside in
                    if inside { previews.hovered = index }
                    else if previews.hovered == index { previews.hovered = nil }
                }
            }
        }
        .padding(9).background(Color.desk, in: RoundedRectangle(cornerRadius: 9))
        .task(id: presentation.settings.activeBackground) {
            previews.background = nil
            guard let url = presentation.settings.activeBackground else { return }
            let image = try? await Media.thumbnail(Clip(url: url, aspect: 1), size: 280)
            if !Task.isCancelled { previews.background = image }
        }
        .task(id: slide.clips) {
            for clip in slide.clips {
                let image = try? await Media.thumbnail(clip, size: 256)
                guard !Task.isCancelled else { return }
                previews.images[clip.id] = image
            }
        }
    }

    private func miniature(_ option: Arrangement) -> some View {
        Miniature(presentation: presentation, slide: slide, frames: option.rects, custom: previews.background) { i in
            if let image = previews.images[slide.clips[i].id] {
                Image(decorative: image, scale: 1).resizable().scaledToFill()
            } else { Color.gray.opacity(0.7) }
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
                LayoutChooser(editor: editor, slide: slide).id(slide.id)
            }
            ForEach(slide.clips) { clip in
                let selected = clip.id == editor.selectedClip
                HStack(spacing: 8) {
                    HStack {
                        Image(systemName: "line.3.horizontal").foregroundStyle(.secondary)
                        Thumbnail(clip: clip).frame(width: 48, height: 44).clipShape(RoundedRectangle(cornerRadius: 4))
                        Text(clip.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 0)
                    }.overlay { SwapSurface(editor: editor, item: .clip(clip.id), name: clip.url.lastPathComponent) }
                    Button { editor.remove(.clip(clip.id)) } label: { Image(systemName: "trash") }.help(L("Aus dem Memory entfernen"))
                }.padding(7).background(selected ? Color.honey.opacity(0.13) : Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))

            }
            if let clip = slide.clips.first(where: { $0.id == editor.selectedClip }) ?? slide.clips.first, clip.video {
                VideoOptions(editor: editor, clip: clip)
            }
        } else { Text(L("Wähle zuerst deine Medien.")) }
    }
}

struct SongRow: View {
    @ObservedObject var editor: Editor
    let song: Song
    @StateObject private var trimming = PopoverState()

    func trim(_ key: WritableKeyPath<Song, Double?>) -> Binding<Double> {
        Binding(get: { song[keyPath: key] ?? 0 },
                set: { editor.trimSong(song.id, key, seconds: $0) })
    }
    var body: some View {
        let name = song.name
        let trimmed = song.playable < song.duration
        HStack(spacing: 6) {
            HStack(spacing: 9) {
                Image(systemName: "line.3.horizontal").foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 3) {
                    Text(name).lineLimit(1).truncationMode(.middle)
                    Text(trimmed ? L("%@ von %@", timestamp(song.playable), timestamp(song.duration)) : timestamp(song.duration))
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 8)
            .overlay { SwapSurface(editor: editor, item: .song(song.id), name: name) }
            Button { trimming.shown.toggle() } label: {
                Image(systemName: "scissors").foregroundStyle(trimmed ? Color.honey : Color.primary)
                    .frame(width: 24, height: 24).contentShape(Rectangle())
            }
            .help(L("Titel kürzen")).accessibilityLabel(L("Titel kürzen"))
            .popover(isPresented: $trimming.shown, arrowEdge: .leading) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(name).font(.headline).lineLimit(2).truncationMode(.middle)
                    Seconds(name: L("Vorne kürzen"), value: trim(\.trimStart),
                            range: 0...max(0, song.duration - (song.trimEnd ?? 0) - 0.1))
                    Seconds(name: L("Hinten kürzen"), value: trim(\.trimEnd),
                            range: 0...max(0, song.duration - (song.trimStart ?? 0) - 0.1))
                    Divider()
                    HStack {
                        Text(L("%@ von %@", timestamp(song.playable), timestamp(song.duration)))
                            .monospacedDigit().foregroundStyle(.secondary)
                        Spacer()
                        Button(L("Fertig")) { trimming.shown = false }.buttonStyle(.bordered)
                    }
                }.padding(16).frame(width: 286)
            }
            Button { editor.remove(.song(song.id)) } label: {
                Image(systemName: "xmark").foregroundStyle(.secondary)
                    .frame(width: 24, height: 24).contentShape(Rectangle())
            }.help(L("Titel entfernen")).accessibilityLabel(L("Titel entfernen"))
        }.buttonStyle(.plain)
    }
}

struct MusicOptions: View {
    @ObservedObject var editor: Editor
    var body: some View {
        SectionTitle(L("Wiedergabeliste"), info:
            L("Ziehe Musik aus dem Finder ins Fenster. Die Überblendung gilt auch für Wiederholungen und dauert höchstens die Hälfte des kürzeren Titels."))
        Button { editor.browseMusic() } label: {
            Label(L("Musik entdecken"), systemImage: "music.note.list")
                .fontWeight(.medium).foregroundStyle(Color.desk).frame(maxWidth: .infinity, minHeight: 28)
                .background(Color.honey, in: Capsule()).contentShape(Capsule())
        }.buttonStyle(.plain)
        Button { editor.importFiles(music: true) } label: {
            Label(L("Eigene Musik hinzufügen"), systemImage: "plus").frame(maxWidth: .infinity)
        }.controlSize(.regular)
        FadeSeconds(editor: editor, name: L("Titel überblenden"), key: \.crossfade, maximum: 60)
        VStack(spacing: 0) {
            ForEach(editor.project.music) { song in
                SongRow(editor: editor, song: song)
                Divider()
            }
        }
        SectionTitle(L("Videoton"))
        Toggle(L("Originalton ein- und ausblenden"), isOn: Binding(get: { editor.project.videoAudio == true }, set: { on in
            editor.edit { $0.videoAudio = on }
        })).toggleStyle(.switch).controlSize(.small)
        if editor.project.videoAudio == true {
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
                            .fixedSize(horizontal: panel == .bookends || panel == .memory, vertical: false)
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
                    VStack(alignment: .leading, spacing: 10) {
                        switch editor.tab {
                        case .memory: MemoryOptions(editor: editor)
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
