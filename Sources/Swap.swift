import SwiftUI

// AppKit lets a local drag advertise only move, never the default copy (+).
// Filmstrip thumbnails expose one slide source and individual clip destinations.
struct SwapSurface: NSViewRepresentable {
    let editor: Editor
    let item: SwapItem
    var thumbnail: Slide? = nil
    var name: String
    func makeNSView(context: Context) -> SwapView { SwapView(frame: .zero) }
    func updateNSView(_ view: SwapView, context: Context) {
        view.editor = editor
        view.item = item
        view.thumbnail = thumbnail
        view.name = name
        switch item {
        case .song: view.toolTip = L("Zum Sortieren ziehen")
        case .slide: view.toolTip = name + L(" · Zum Verschieben zwischen Slides ziehen")
        case .clip: view.toolTip = name + L(" · Zum Tauschen auf ein anderes Bild ziehen")
        }
        view.setAccessibilityLabel(name)
    }
}

// Keep drop targets in the gaps even when the hints are hidden, so the strip
// doesn't shift under the pointer when the drag begins.
struct SlideGap: NSViewRepresentable {
    @ObservedObject var editor: Editor
    let index: Int
    func makeNSView(context: Context) -> SwapView { SwapView(frame: .zero) }
    func updateNSView(_ view: SwapView, context: Context) {
        view.editor = editor
        view.gap = index
        view.needsDisplay = true
    }
}

final class SwapView: NSView, NSDraggingSource {
    private static let type = NSPasteboard.PasteboardType("app.bettermemory.mac.swap")
    weak var editor: Editor?
    var item: SwapItem?
    var gap: Int?
    var thumbnail: Slide?
    var name = ""
    var source: SwapItem?
    private var start: NSPoint?
    enum Action: Equatable {
        case swap(SwapItem), add(UUID), insert(Int), full
        case files([URL], Editor.ImportTarget?)
        case reorder(UUID, after: Bool)
    }
    struct Destination {
        let source: SwapItem?
        let action: Action
        let rect: CGRect
        var valid: Bool {
            if case .full = action { return false }
            return true
        }
    }
    private var highlight: Destination? { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([Self.type, .fileURL])
    }
    required init?(coder: NSCoder) { nil }
    override func resetCursorRects() {
        if item != nil { addCursorRect(bounds, cursor: .openHand) }
    }
    override func mouseDown(with event: NSEvent) { start = event.locationInWindow }
    override func mouseUp(with event: NSEvent) {
        guard start != nil, let item, let editor else { return }
        start = nil
        guard window?.makeFirstResponder(nil) != false else { return }
        switch item {
        case .song: break
        case .slide(let id):
            editor.selectedClip = nil
            if let i = editor.project.slides.firstIndex(where: { $0.id == id }) { editor.select(i) }
        case .clip(let id): editor.chooseClip(id)
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let item else { return nil }
        let menu = NSMenu()
        let title: String
        switch item {
        case .song: title = L("Titel entfernen")
        case .slide: title = L("Slide entfernen")
        case .clip: title = L("Aus dem Memory entfernen")
        }
        let entry = menu.addItem(withTitle: title,
                                 action: #selector(removeItem), keyEquivalent: "")
        entry.target = self
        return menu
    }
    @objc private func removeItem() {
        guard let item else { return }
        editor?.remove(item)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start, let item, let editor, !editor.busy,
              hypot(event.locationInWindow.x - start.x, event.locationInWindow.y - start.y) > 4 else { return }
        self.start = nil
        editor.pause()
        let payload = NSPasteboardItem()
        payload.setString(item.id.uuidString, forType: Self.type)
        let drag = NSDraggingItem(pasteboardWriter: payload)
        let label = item.isSlide ? name : String(name.prefix(24))
        let text = NSAttributedString(string: label, attributes: [
            .font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: NSColor.white
        ])
        let size = CGSize(width: ceil(text.size().width) + 22, height: 28)
        let badge = NSImage(size: size, flipped: false) { rect in
            NSColor(white: 0.1, alpha: 0.88).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 9, yRadius: 9).fill()
            text.draw(at: CGPoint(x: 11, y: 7))
            return true
        }
        let point = convert(event.locationInWindow, from: nil)
        drag.setDraggingFrame(NSRect(x: point.x + 10, y: point.y + 12, width: size.width, height: size.height), contents: badge)
        source = item
        editor.dragSource = item
        needsDisplay = true
        beginDraggingSession(with: [drag], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? .move : []
    }
    func ignoreModifierKeys(for session: NSDraggingSession) -> Bool { true }
    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        editor?.dragSource = nil
        source = nil
        highlight = nil
    }

    func target(for source: SwapItem, at point: NSPoint) -> (SwapItem, CGRect)? {
        guard let item, !item.isSong, !source.isSong, bounds.contains(point), item != source else { return nil }
        if source.isSlide == item.isSlide { return (item, bounds) }
        guard !source.isSlide, let thumbnail else { return nil }
        let tiles = (editor?.presentation ?? SlidePresentation(Project())).placements(for: thumbnail)
        for (clip, tile) in zip(thumbnail.clips, tiles).reversed() {
            let frame = tile.card.applying(CGAffineTransform(scaleX: bounds.width / 16, y: bounds.height / 9))
            let tr = CGAffineTransform(translationX: frame.midX, y: frame.midY)
                .rotated(by: -tile.degrees * .pi / 180).translatedBy(x: -frame.midX, y: -frame.midY)
            if frame.contains(point.applying(tr)), clip.id != source.id { return (.clip(clip.id), frame) }
        }
        return nil
    }
    func destination(for source: SwapItem, at point: NSPoint, modifiers: NSEvent.ModifierFlags) -> Destination? {
        guard bounds.contains(point) else { return nil }
        if case .song(let id) = source {
            guard case .song(let target) = item, id != target, let songs = editor?.project.music,
                  let from = songs.firstIndex(where: { $0.id == id }),
                  let to = songs.firstIndex(where: { $0.id == target }) else { return nil }
            // For adjacent rows there is only one possible change of order.
            let after = abs(from - to) == 1 ? from < to : point.y >= bounds.midY
            return Destination(source: source, action: .reorder(target, after: after), rect: bounds)
        }
        if let gap {
            guard editor?.project.insertionSource(source, at: gap) != nil else { return nil }
            return Destination(source: source, action: .insert(gap), rect: bounds)
        }
        if let thumbnail, modifiers.contains(.command) {
            guard let id = editor?.draggedClip(source), thumbnail.intro == nil,
                  !thumbnail.clips.contains(where: { $0.id == id }) else { return nil }
            let action: Action = thumbnail.hasRoom ? .add(thumbnail.id) : .full
            return Destination(source: .clip(id), action: action, rect: bounds)
        }
        guard let (target, rect) = target(for: source, at: point) else { return nil }
        return Destination(source: source, action: .swap(target), rect: rect)
    }

    func fileDestination(_ pasteboard: NSPasteboard) -> Destination? {
        guard let editor, !editor.busy,
              let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
              !urls.isEmpty else { return nil }
        let action: Action
        if item?.isSong == true {
            action = .files(urls, nil)
        } else if !urls.contains(where: { Media.isVisual($0) || $0.hasDirectoryPath }) {
            // Music and saved projects retain their window-wide drop behavior.
            guard urls.contains(where: { Media.isAudio($0) || $0.pathExtension.lowercased() == "bettermemory" }) else { return nil }
            action = .files(urls, nil)
        } else if let gap {
            action = .files(urls, .gap(gap))
        } else if let slide = thumbnail ?? editor.slide, slide.intro == nil {
            action = slide.hasRoom ? .files(urls, .slide(slide.id)) : .full
        } else { return nil }
        return Destination(source: nil, action: action, rect: bounds)
    }

    private func destination(_ info: NSDraggingInfo) -> Destination? {
        if let sender = info.draggingSource as? SwapView {
            guard sender.editor === editor, let source = sender.source else { return nil }
            return destination(for: source, at: convert(info.draggingLocation, from: nil), modifiers: NSEvent.modifierFlags)
        }
        // Finder URLs are read once on entry, never on every mouse move.
        return highlight
    }
    override func wantsPeriodicDraggingUpdates() -> Bool { true }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if !(sender.draggingSource is SwapView) { highlight = fileDestination(sender.draggingPasteboard) }
        return draggingUpdated(sender)
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        if thumbnail != nil || gap != nil || item?.isSong == true, let event = NSApp.currentEvent { _ = autoscroll(with: event) }
        highlight = destination(sender)
        guard let highlight, highlight.valid else { return [] }
        return highlight.source == nil ? .copy : .move
    }
    override func draggingEnded(_ sender: NSDraggingInfo) { highlight = nil }
    override func draggingExited(_ sender: NSDraggingInfo?) { highlight = nil }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { destination(sender)?.valid == true }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        defer { highlight = nil }
        guard let drop = destination(sender) else { return false }
        return perform(drop)
    }

    func perform(_ drop: Destination) -> Bool {
        guard let editor else { return false }
        switch drop.action {
        case .reorder(let target, let after):
            guard case .song(let id) = drop.source else { return false }
            return editor.moveSong(id, relativeTo: target, after: after)
        case .files(let urls, let target): return editor.dropFiles(urls, at: target)
        case .swap(let to):
            guard let source = drop.source else { return false }
            return editor.exchange(source, to)
        case .add(let target):
            guard let source = drop.source else { return false }
            return editor.move(source.id, into: target)
        case .insert(let index):
            guard let source = drop.source else { return false }
            return editor.insertSlide(for: source, at: index)
        case .full: return false
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        if item?.isSong == true {
            guard case .reorder(_, let after) = highlight?.action else { return }
            NSColor(Color.honey).setFill()
            NSBezierPath(roundedRect: CGRect(x: 0, y: after ? bounds.maxY - 3 : 0,
                                            width: bounds.width, height: 3), xRadius: 1.5, yRadius: 1.5).fill()
            return
        }
        if let gap {
            if highlight == nil {
                guard let editor, let dragging = editor.dragSource,
                      editor.project.insertionSource(dragging, at: gap) != nil else { return }
            }
            let active = highlight != nil
            let x = bounds.midX, y = bounds.midY
            if (highlight?.source ?? editor?.dragSource)?.isSlide == true {
                // Inserting an existing slide moves it. Reserve the plus for new slides.
                let inset: CGFloat = active ? 5 : bounds.height * 0.32
                let width: CGFloat = active ? 3 : 2
                NSColor(Color.honey).withAlphaComponent(active ? 1 : 0.5).setFill()
                NSBezierPath(roundedRect: bounds.insetBy(dx: x - width / 2, dy: inset),
                             xRadius: 1, yRadius: 1).fill()
                if active {
                    for edge in [inset, bounds.maxY - inset] {
                        NSBezierPath(ovalIn: NSRect(x: x - 4, y: edge - 4, width: 8, height: 8)).fill()
                    }
                }
                return
            }
            let mint = NSColor(srgbRed: 0.55, green: 0.93, blue: 0.75, alpha: 1)
            let radius: CGFloat = active ? 9 : 6
            mint.withAlphaComponent(active ? 1 : 0.55).setFill()
            if active {
                NSBezierPath(roundedRect: bounds.insetBy(dx: x - 1.5, dy: 1), xRadius: 1.5, yRadius: 1.5).fill()
            }
            NSBezierPath(ovalIn: NSRect(x: x-radius, y: y-radius, width: radius*2, height: radius*2)).fill()
            NSColor.black.setFill()
            let arm: CGFloat = active ? 5 : 3.5
            NSRect(x: x-arm, y: y-1, width: arm*2, height: 2).fill()
            NSRect(x: x-1, y: y-arm, width: 2, height: arm*2).fill()
            return
        }
        guard let rect = highlight?.rect ?? (source != nil ? bounds : nil) else { return }
        let frame = NSBezierPath(roundedRect: rect.insetBy(dx: 2, dy: 2), xRadius: 5, yRadius: 5)
        let color: NSColor
        let text: String
        switch highlight?.action {
        case .add, .files:
            text = L("+  Hinzufügen")
            color = NSColor(srgbRed: 0.55, green: 0.93, blue: 0.75, alpha: 1)
        case .full:
            text = L("Slide voll")
            color = NSColor(srgbRed: 1, green: 0.54, blue: 0.48, alpha: 1)
        default:
            text = rect.width > 98 ? L("↔  Tauschen") : "↔"
            color = NSColor(srgbRed: 1, green: 0.74, blue: 0.4, alpha: 1)
        }
        NSColor.black.withAlphaComponent(0.35).setFill()
        frame.fill()
        frame.lineWidth = 3
        if highlight == nil {
            frame.setLineDash([6, 4], count: 2, phase: 0)
            NSColor.white.setStroke()
        } else { color.setStroke() }
        frame.stroke()
        guard highlight != nil else { return }
        let label = NSAttributedString(string: text,
            attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .bold), .foregroundColor: NSColor.black])
        let size = label.size()
        let box = CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height)
        color.setFill()
        NSBezierPath(roundedRect: box.insetBy(dx: -6, dy: -3), xRadius: 5, yRadius: 5).fill()
        label.draw(in: box)
    }
}
