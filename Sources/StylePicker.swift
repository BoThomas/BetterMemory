import SwiftUI
import UniformTypeIdentifiers

struct Miniature<Content: View>: View {
    let presentation: SlidePresentation
    let slide: Slide?
    var frames: [CGRect]?
    var custom: CGImage?
    @ViewBuilder var content: (Int) -> Content

    var body: some View {
        let settings = presentation.settings
        let tiles = slide.map { presentation.placements(for: $0, frames: frames) } ?? []
        Color(cgColor: settings.look.base).aspectRatio(16.0 / 9, contentMode: .fit).overlay {
            GeometryReader { geo in
                let s = geo.size.width / 16
                if settings.look == .stack {
                    if case .preset(let paper) = settings.surface {
                        Color(cgColor: paper.tint)
                    } else if let custom {
                        Image(decorative: custom, scale: 1).resizable().scaledToFill()
                            .frame(width: geo.size.width, height: geo.size.height).clipped()
                    }
                }
                ForEach(tiles.indices, id: \.self) { i in
                    let tile = tiles[i]
                    let box = tile.card, photo = tile.photo
                    ZStack {
                        if box != photo {
                            RoundedRectangle(cornerRadius: tile.radius * s).fill(.white)
                                .shadow(color: .black.opacity(0.45), radius: s * 0.1, y: s * 0.1)
                        }
                        content(i)
                            .frame(width: photo.width*s, height: photo.height*s)
                            .clipShape(RoundedRectangle(cornerRadius: tile.radius*s))
                            .offset(y: (photo.midY - box.midY)*s)
                    }
                    .frame(width: box.width*s, height: box.height*s)
                    .rotationEffect(.degrees(tile.degrees))
                    .position(x: box.midX*s, y: box.midY*s)
                }
            }
        }.clipped()
    }
}

struct StylePicker: View {
    @ObservedObject var editor: Editor
    private final class Model: ObservableObject {
        @Published var hovered: MemoryStyle?
        @Published var images: [UUID: CGImage] = [:]
        @Published var custom: CGImage?
    }
    @StateObject private var model = Model()
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        let settings = editor.project.settings
        let slide = editor.slide?.intro == nil ? editor.slide : editor.project.slides.dropFirst().first
        HStack {
            SectionTitle(L("Stil"))
            Spacer()
            Text((model.hovered ?? settings.look).name).foregroundStyle(.secondary)
        }
        HStack(spacing: 7) {
            ForEach(MemoryStyle.allCases, id: \.self) { style in
                option(style, slide: slide, settings: settings)
            }
        }
        .padding(.vertical, 2)
        .task(id: slide?.clips) {
            guard let slide else { return }
            var result: [UUID: CGImage] = [:]
            for clip in slide.clips {
                result[clip.id] = try? await Media.thumbnail(clip, size: 200)
                if Task.isCancelled { return }
            }
            model.images = result
        }
        .task(id: settings.surface.url) {
            model.custom = nil
            guard let url = settings.surface.url else { return }
            let image = try? await Media.thumbnail(Clip(url: url, aspect: 1), size: 200)
            if !Task.isCancelled { model.custom = image }
        }
        if settings.look == .stack { BackgroundPicker(editor: editor) }
    }

    private func option(_ style: MemoryStyle, slide: Slide?, settings: Settings) -> some View {
        var sample = editor.presentation
        sample.settings.style = style
        let selected = style == settings.look
        let active = model.hovered == style && !reduced
        return Button {
            guard !selected else { return }
            editor.edit { $0.settings.style = style == .classic ? nil : style }
        } label: {
            Miniature(presentation: sample, slide: slide, custom: model.custom) { i in
                if let slide, let image = model.images[slide.clips[i].id] {
                    Image(decorative: image, scale: 1).resizable().scaledToFill()
                        .scaleEffect(active ? 1.14 : 1)
                        .animation(.easeInOut(duration: active ? 1.2 : 0.25), value: active)
                } else { Color.gray.opacity(0.5) }
            }
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .stroke(selected ? Color.honey : .white.opacity(active ? 0.8 : 0), lineWidth: 2).padding(-2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(style.name).accessibilityAddTraits(selected ? .isSelected : [])
        .onHover { inside in
            if inside { model.hovered = style }
            else if model.hovered == style { model.hovered = nil }
        }
        .help(style.name)
    }
}

private struct BackgroundPicker: View {
    @ObservedObject var editor: Editor

    func selectImage() {
        editor.pause()
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            _ = try Media.photo(url, pixels: 256)
            editor.edit { $0.settings.backdrop = .image(url) }
        } catch { editor.message = error.localizedDescription }
    }

    var body: some View {
        let current = editor.project.settings.surface
        HStack {
            Text(L("Hintergrund"))
            Spacer()
            Menu {
                ForEach(Paper.allCases, id: \.self) { paper in
                    Button {
                        editor.edit { $0.settings.backdrop = paper == .linen ? nil : .preset(paper) }
                    } label: {
                        if current == .preset(paper) { Label(L(paper.rawValue), systemImage: "checkmark") }
                        else { Text(L(paper.rawValue)) }
                    }
                }
                Divider()
                Button(L("Eigenes Bild …"), action: selectImage)
            } label: {
                switch current {
                case .preset(let paper):
                    HStack {
                        Circle().fill(Color(cgColor: paper.tint)).frame(width: 11, height: 11)
                        Text(L(paper.rawValue))
                    }
                case .image(let url): Text(url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                }
            }.frame(maxWidth: 145)
        }
    }
}
