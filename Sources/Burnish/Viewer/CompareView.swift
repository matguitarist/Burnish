import AppKit
import BurnishKit
import SwiftUI
import UniformTypeIdentifiers

/// The picture, with its result to the right of a divider that can be dragged. Pinch, scroll and double-click zoom
/// and move both together.
struct CompareView: NSViewRepresentable {
    let before: CGImage
    let after: CGImage?
    /// The original's size: the picture is laid out in its pixels.
    let size: CGSize
    /// Pixel art is shown with hard pixels at every zoom.
    let isPixelArt: Bool
    let state: ViewerState
    /// What dragging the picture out of the window writes.
    let export: DragExport?

    func makeNSView(context: Context) -> CompareNSView { CompareNSView() }

    func updateNSView(_ view: CompareNSView, context: Context) {
        // Read here so that SwiftUI calls this again when they change.
        _ = (state.scale, state.center, state.divider, state.showsOriginal)
        view.show(self)
    }
}

/// A result that can be dragged to the Finder or another app.
struct DragExport {
    let name: String
    let type: UTType
    let write: @Sendable (URL) throws -> Void
}

final class CompareNSView: NSView, NSDraggingSource {
    private var content: CompareView?
    private var state: ViewerState? { content?.state }
    private let beforeLayer = CALayer()
    private let afterLayer = CALayer()
    private let clip = CALayer()
    private let line = CALayer()
    private let handle = CALayer()
    private enum Drag { case divider, pan, export(NSPoint), none }
    private var drag = Drag.none
    private var promise: PromiseWriter?
    static let handleSize: CGFloat = 28

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        clip.masksToBounds = true
        clip.addSublayer(afterLayer)
        for layer in [beforeLayer, clip, line, handle] { self.layer?.addSublayer(layer) }
        for layer in [beforeLayer, afterLayer] { layer.minificationFilter = .trilinear }
        handle.cornerRadius = Self.handleSize / 2
        handle.contentsGravity = .center
        for layer in [line, handle] {
            layer.shadowOpacity = 0.35
            layer.shadowRadius = 3
            layer.shadowOffset = .zero
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ content: CompareView) {
        let old = self.content
        self.content = content
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if old?.before !== content.before { beforeLayer.contents = content.before }
        if old?.after !== content.after { afterLayer.contents = content.after }
        CATransaction.commit()
        let isComparing = content.after != nil
        setAccessibilityRole(isComparing ? .slider : .image)
        setAccessibilityLabel(isComparing ? String(localized: "Before and after") : String(localized: "Picture"))
        needsLayout = true
    }

    // MARK: Layout

    /// The picture's place in the view, at the current zoom.
    private var pictureFrame: CGRect {
        guard let content, let state else { return .zero }
        let scale = state.currentScale
        let size = CGSize(width: content.size.width * scale, height: content.size.height * scale)
        func origin(_ view: CGFloat, _ picture: CGFloat, _ center: CGFloat) -> CGFloat {
            picture <= view ? (view - picture) / 2 : min(max(view / 2 - picture * center, view - picture), 0)
        }
        return CGRect(x: origin(bounds.width, size.width, state.center.x), y: origin(bounds.height, size.height, state.center.y),
                      width: size.width, height: size.height)
    }

    private var visibleFrame: CGRect { pictureFrame.intersection(bounds) }
    private var dividerX: CGFloat { visibleFrame.minX + visibleFrame.width * (state?.divider ?? 0.5) }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        guard let content, let state, bounds.width > 0, bounds.height > 0 else { return }
        let backing = window?.backingScaleFactor ?? 2
        let room = bounds.insetBy(dx: Space.margin, dy: Space.margin)
        let fit = max(min(room.width / content.size.width, room.height / content.size.height), 0.001)
        let factor = content.after.map { CGFloat(max($0.width, $0.height)) / max(content.size.width, content.size.height) } ?? 1
        // Written only when they change: the percentage in the window follows them.
        if state.fitScale != fit { state.fitScale = fit }
        if state.backingScale != backing { state.backingScale = backing }
        if state.factor != factor { state.factor = factor }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let frame = pictureFrame
        let comparing = content.after != nil && !state.showsOriginal
        beforeLayer.frame = frame
        clip.isHidden = !comparing
        line.isHidden = !comparing
        handle.isHidden = !comparing
        if comparing {
            let x = dividerX
            clip.frame = CGRect(x: x, y: 0, width: max(bounds.width - x, 0), height: bounds.height)
            afterLayer.frame = frame.offsetBy(dx: -x, dy: 0)
            let visible = visibleFrame
            line.frame = CGRect(x: x - 1, y: visible.minY, width: 2, height: visible.height)
            handle.frame = CGRect(x: x - Self.handleSize / 2, y: visible.midY - Self.handleSize / 2, width: Self.handleSize, height: Self.handleSize)
        }
        // From 200% up, pixels show as squares.
        // Both sides the same way, or the comparison would flatter one of them.
        for layer in [beforeLayer, afterLayer] { layer.magnificationFilter = content.isPixelArt ? .nearest : .linear }
        for layer in [beforeLayer, afterLayer, clip, line, handle] { layer.contentsScale = backing }
        CATransaction.commit()
        window?.invalidateCursorRects(for: self)
    }

    override func updateLayer() {}

    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); colorHandle() }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); colorHandle() }

    private func colorHandle() {
        // White in both looks, like the crop handles in Photos: the divider lies on a picture, not on the window.
        line.backgroundColor = .white
        handle.backgroundColor = .white
        let symbol = NSImage(systemSymbolName: "arrow.left.and.right", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 12, weight: .semibold).applying(.init(paletteColors: [.black])))
        handle.contents = symbol.map { image in
            NSImage(size: image.size, flipped: false) { image.draw(in: $0); return true }
        }
    }

    // MARK: Mouse and trackpad

    override func resetCursorRects() {
        guard content?.after != nil else { return }
        addCursorRect(CGRect(x: dividerX - 8, y: visibleFrame.minY, width: 16, height: visibleFrame.height), cursor: .resizeLeftRight)
    }

    override var acceptsFirstResponder: Bool { content?.after != nil }
    override var focusRingMaskBounds: NSRect { handle.frame }
    override func drawFocusRingMask() { NSBezierPath(ovalIn: handle.frame).fill() }

    override func mouseDown(with event: NSEvent) {
        guard let content, let state else { return }
        let point = convert(event.locationInWindow, from: nil)
        if event.clickCount == 2 { zoom(at: point) { state.toggleFit() }; return }
        if content.after != nil, !state.showsOriginal, abs(point.x - dividerX) <= 10 || handle.frame.contains(point) {
            drag = .divider
        } else if pictureFrame.width > bounds.width || pictureFrame.height > bounds.height {
            drag = .pan
            NSCursor.closedHand.push()
        } else if content.export != nil, pictureFrame.contains(point) {
            drag = .export(point)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        switch drag {
        case .divider: moveDivider(to: point.x)
        case .pan: pan(x: event.deltaX, y: event.deltaY)
        case .export(let start):
            if hypot(point.x - start.x, point.y - start.y) > 4 { drag = .none; beginExport(with: event) }
        case .none: break
        }
    }

    override func mouseUp(with event: NSEvent) {
        if case .pan = drag { NSCursor.pop() }
        drag = .none
    }

    func moveDivider(to x: CGFloat) {
        let visible = visibleFrame
        if visible.width > 0 { state?.divider = (x - visible.minX) / visible.width }
    }

    private func pan(x: CGFloat, y: CGFloat) {
        guard let state else { return }
        let frame = pictureFrame
        // From where the picture really is, so moving past an edge doesn't have to be undone first.
        func center(_ origin: CGFloat, _ length: CGFloat, _ view: CGFloat, _ delta: CGFloat) -> CGFloat {
            length <= view ? 0.5 : min(max(view / 2 - origin - delta, view / 2), length - view / 2) / length
        }
        state.center = CGPoint(x: center(frame.minX, frame.width, bounds.width, x), y: center(frame.minY, frame.height, bounds.height, y))
    }

    override func scrollWheel(with event: NSEvent) {
        let step: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 10
        if event.modifierFlags.contains(.command) {
            zoom(at: convert(event.locationInWindow, from: nil)) {
                self.state?.setScale((self.state?.currentScale ?? 1) * exp(event.scrollingDeltaY * step / 200))
            }
        } else {
            pan(x: event.scrollingDeltaX * step, y: event.scrollingDeltaY * step)
        }
    }

    override func magnify(with event: NSEvent) { magnify(by: event.magnification, at: convert(event.locationInWindow, from: nil)) }

    func magnify(by magnification: CGFloat, at point: NSPoint) {
        zoom(at: point) { self.state?.setScale((self.state?.currentScale ?? 1) * (1 + magnification)) }
    }

    override func smartMagnify(with event: NSEvent) { zoom(at: convert(event.locationInWindow, from: nil)) { self.state?.toggleFit() } }

    /// Changes the zoom and keeps the point under the pointer in place.
    private func zoom(at point: NSPoint, _ change: () -> Void) {
        guard let state else { return }
        let old = pictureFrame
        guard old.width > 0 else { return }
        let u = (point.x - old.minX) / old.width, v = (point.y - old.minY) / old.height
        change()
        guard state.scale != nil else { return }
        let new = pictureFrame.size
        func center(_ at: CGFloat, _ length: CGFloat, _ view: CGFloat, _ pointer: CGFloat) -> CGFloat {
            length <= view ? 0.5 : min(max(at * length - pointer + view / 2, view / 2), length - view / 2) / length
        }
        state.center = CGPoint(x: center(u, new.width, bounds.width, point.x), y: center(v, new.height, bounds.height, point.y))
    }

    // MARK: Keyboard and VoiceOver

    override func keyDown(with event: NSEvent) {
        switch event.specialKey {
        case .leftArrow: state?.divider -= 0.05
        case .rightArrow: state?.divider += 0.05
        default: super.keyDown(with: event)
        }
    }

    override func accessibilityValue() -> Any? {
        guard content?.after != nil, let state else { return nil }
        return String(localized: "\(Int(((1 - state.divider) * 100).rounded()))% after", comment: "VoiceOver: how much of the picture shows the result")
    }

    override func accessibilityPerformIncrement() -> Bool { state?.divider -= 0.05; return true }
    override func accessibilityPerformDecrement() -> Bool { state?.divider += 0.05; return true }

    // MARK: Dragging out

    private func beginExport(with event: NSEvent) {
        guard let content, let export = content.export else { return }
        let writer = PromiseWriter(export)
        promise = writer
        let item = NSDraggingItem(pasteboardWriter: NSFilePromiseProvider(fileType: export.type.identifier, delegate: writer))
        let side: CGFloat = 96, scale = min(side / content.size.width, side / content.size.height)
        let size = CGSize(width: content.size.width * scale, height: content.size.height * scale)
        let point = convert(event.locationInWindow, from: nil)
        item.setDraggingFrame(CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height),
                              contents: NSImage(cgImage: content.after ?? content.before, size: size))
        beginDraggingSession(with: [item], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? .copy : []
    }
}

/// Writes a dragged result where it was dropped, away from the main thread.
private final class PromiseWriter: NSObject, NSFilePromiseProviderDelegate {
    private let name: String
    private nonisolated let write: @Sendable (URL) throws -> Void
    private nonisolated let queue = OperationQueue()

    init(_ export: DragExport) {
        name = export.name
        write = export.write
    }

    func filePromiseProvider(_ provider: NSFilePromiseProvider, fileNameForType fileType: String) -> String { name }

    nonisolated func operationQueue(for provider: NSFilePromiseProvider) -> OperationQueue { queue }

    nonisolated func filePromiseProvider(_ provider: NSFilePromiseProvider, writePromiseTo url: URL,
                                         completionHandler: @escaping ((any Error)?) -> Void) {
        do { try write(url); completionHandler(nil) } catch { completionHandler(error) }
    }
}
