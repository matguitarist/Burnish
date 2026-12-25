import SwiftUI

/// How the large picture is shown: zoom, the divider, and the original while Space is held.
@Observable
final class ViewerState {
    /// Nil fits the picture in the window; else screen points per pixel of the original.
    var scale: CGFloat?
    /// The point of the picture at the middle of the view, from 0 to 1 on each side.
    var center = CGPoint(x: 0.5, y: 0.5)
    /// Where the divider stands across the visible part of the picture, from 0 to 1.
    var divider: CGFloat {
        get { dividerPlace }
        set { dividerPlace = min(max(newValue, 0), 1) }
    }
    private var dividerPlace: CGFloat = 0.5
    var showsOriginal = false

    /// What the view on screen measures, for the zoom commands and the percentage.
    var fitScale: CGFloat = 1
    var backingScale: CGFloat = 2
    /// Pixels of the result for one of the original.
    var factor: CGFloat = 1

    static let largestZoom: CGFloat = 8

    /// 1 shows one pixel of the result (or of the original, before there is one) on one pixel of the screen.
    var zoom: CGFloat { currentScale * backingScale / factor }
    var currentScale: CGFloat { scale ?? fitScale }
    private var largestScale: CGFloat { max(Self.largestZoom * factor / backingScale, fitScale) }

    func reset() {
        scale = nil
        center = CGPoint(x: 0.5, y: 0.5)
        divider = 0.5
        showsOriginal = false
    }

    func fit() { scale = nil; center = CGPoint(x: 0.5, y: 0.5) }
    func actualSize() { setScale(factor / backingScale) }
    func toggleFit() { if scale == nil { actualSize() } else { fit() } }

    func setScale(_ new: CGFloat) {
        let new = min(new, largestScale)
        if new <= fitScale { fit() } else { scale = new }
    }

    /// Steps through 25%, 50%, 100%, 200%, 400%, 800%.
    func zoomIn() { step([0.25, 0.5, 1, 2, 4, 8].first { $0 > zoom * 1.01 } ?? 8) }
    func zoomOut() { step([8, 4, 2, 1, 0.5, 0.25].first { $0 < zoom * 0.99 } ?? 0) }
    private func step(_ zoom: CGFloat) { setScale(zoom * factor / backingScale) }
}
