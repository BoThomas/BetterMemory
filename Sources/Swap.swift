import SwiftUI

enum SwapItem: Equatable {
    case slide(UUID)
    case clip(UUID)

    var id: UUID {
        switch self { case .slide(let id), .clip(let id): return id }
    }
    var isSlide: Bool {
        if case .slide = self { return true }
        return false
    }
}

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
        view.toolTip = name + (item.isSlide ? L(" · Auf eine andere Slide ziehen") : L(" · Zum Tauschen auf ein anderes Bild ziehen"))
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
        case swap(SwapItem), add(UUID), insert(UUID, Int), full
    }
    struct Destination {
        let source: SwapItem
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
        registerForDraggedTypes([Self.type])
    }
    required init?(coder: NSCoder) { nil }
    override func resetCursorRects() {
        if item != nil { addCursorRect(bounds, cursor: .openHand) }
    }
    override func mouseDown(with event: NSEvent) { start = event.locationInWindow }
    override func mouseUp(with event: NSEvent) {
        guard start != nil, let item, let editor else { return }
        start = nil
        switch item {
        case .slide(let id):
            if let i = editor.project.slides.firstIndex(where: { $0.id == id }) { editor.select(i) }
        case .clip(let id): editor.chooseClip(id)
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard item != nil else { return nil }
        let menu = NSMenu()
        let entry = menu.addItem(withTitle: item?.isSlide == true ? L("Slide entfernen") : L("Aus dem Film entfernen"),
                                 action: #selector(removeItem), keyEquivalent: "")
        entry.target = self
        return menu
    }
    @objc private func removeItem() {
        guard let item else { return }
        editor?.edit { project in
            if item.isSlide { project.slides.removeAll { $0.id == item.id } }
            else { project.remove(item.id) }
        }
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
        guard let item, bounds.contains(point), item != source else { return nil }
        if source.isSlide == item.isSlide { return (item, bounds) }
        guard !source.isSlide, let thumbnail else { return nil }
        for (clip, rect) in zip(thumbnail.clips, thumbnail.frames) {
            let frame = rect.applying(CGAffineTransform(scaleX: bounds.width / 16, y: bounds.height / 9))
            if frame.contains(point), clip.id != source.id { return (.clip(clip.id), frame) }
        }
        return nil
    }
    func destination(for source: SwapItem, at point: NSPoint, modifiers: NSEvent.ModifierFlags) -> Destination? {
        guard bounds.contains(point) else { return nil }
        if let gap {
            guard let id = editor?.insertionClip(source, at: gap) else { return nil }
            return Destination(source: source, action: .insert(id, gap), rect: bounds)
        }
        if let thumbnail, modifiers.contains(.control) {
            guard let id = editor?.draggedClip(source), thumbnail.intro == nil,
                  !thumbnail.clips.contains(where: { $0.id == id }) else { return nil }
            let action: Action = thumbnail.hasRoom ? .add(thumbnail.id) : .full
            return Destination(source: .clip(id), action: action, rect: bounds)
        }
        guard let (target, rect) = target(for: source, at: point) else { return nil }
        return Destination(source: source, action: .swap(target), rect: rect)
    }

    private func destination(_ info: NSDraggingInfo) -> Destination? {
        guard let sender = info.draggingSource as? SwapView, sender.editor === editor,
              let source = sender.source else { return nil }
        return destination(for: source, at: convert(info.draggingLocation, from: nil), modifiers: NSEvent.modifierFlags)
    }
    override func wantsPeriodicDraggingUpdates() -> Bool { true }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        if thumbnail != nil || gap != nil, let event = NSApp.currentEvent { _ = autoscroll(with: event) }
        highlight = destination(sender)
        return highlight?.valid == true ? .move : []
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
        case .swap(let to): return editor.exchange(drop.source, to)
        case .add(let target): return editor.move(drop.source.id, into: target)
        case .insert(let clipID, let index): return editor.insertSlide(for: clipID, at: index)
        case .full: return false
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        if let gap {
            guard let editor, let dragging = editor.dragSource,
                  editor.insertionClip(dragging, at: gap) != nil else { return }
            let active = highlight != nil
            let mint = NSColor(srgbRed: 0.55, green: 0.93, blue: 0.75, alpha: 1)
            let x = bounds.midX, y = bounds.midY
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
        case .add:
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
