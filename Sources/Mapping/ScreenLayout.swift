import AppKit
import CoreGraphics

/// All displays in **CG global coordinates** (points, top-left origin of the primary display).
/// The only place Cocoa (bottom-left origin) and CG coordinates are converted.
struct ScreenLayout: Sendable, Equatable {
    var screens: [CGRect]
    /// Height of the primary display (the one with the menu bar), used for Cocoa ↔ CG conversion.
    var primaryHeight: CGFloat

    static let fallback = ScreenLayout(screens: [CGRect(x: 0, y: 0, width: 1440, height: 900)], primaryHeight: 900)

    /// `cocoaFrames[0]` must be the primary display (as in `NSScreen.screens`).
    static func fromCocoa(_ cocoaFrames: [CGRect]) -> ScreenLayout {
        guard let primary = cocoaFrames.first else { return .fallback }
        let h = primary.height
        return ScreenLayout(screens: cocoaFrames.map { cgRect(fromCocoa: $0, primaryHeight: h) }, primaryHeight: h)
    }

    @MainActor static func current() -> ScreenLayout {
        fromCocoa(NSScreen.screens.map(\.frame))
    }

    static func cgRect(fromCocoa r: CGRect, primaryHeight h: CGFloat) -> CGRect {
        CGRect(x: r.minX, y: h - r.maxY, width: r.width, height: r.height)
    }

    /// CG global point → Cocoa global point (and back: the conversion is its own inverse).
    func cocoaPoint(fromCG p: CGPoint) -> CGPoint { CGPoint(x: p.x, y: primaryHeight - p.y) }
}

/// Maps the calibrated [0,1]² onto the bounding box of all displays, then pulls any point that
/// falls in a gap between displays onto the nearest real screen.
struct ScreenMapper: Sendable, Equatable {
    let layout: ScreenLayout
    let bounds: CGRect

    init(layout: ScreenLayout) {
        let l = layout.screens.isEmpty ? .fallback : layout
        self.layout = l
        self.bounds = l.screens.dropFirst().reduce(l.screens[0]) { $0.union($1) }
    }

    func map(_ u: SIMD2<Float>) -> CGPoint {
        let x = bounds.minX + CGFloat(min(max(u.x, 0), 1)) * bounds.width
        let y = bounds.minY + CGFloat(min(max(u.y, 0), 1)) * bounds.height
        return clamp(CGPoint(x: x, y: y))
    }

    /// The nearest point that is on a display. Max edges are exclusive, so we stay 1 pt inside.
    func clamp(_ p: CGPoint) -> CGPoint {
        var best = p
        var bestDistance = CGFloat.infinity
        for r in layout.screens {
            let q = CGPoint(x: min(max(p.x, r.minX), r.maxX - 1), y: min(max(p.y, r.minY), r.maxY - 1))
            let d = hypot(q.x - p.x, q.y - p.y)
            if d == 0 { return q }
            if d < bestDistance { bestDistance = d; best = q }
        }
        return best
    }

    func screenIndex(containing p: CGPoint) -> Int? {
        layout.screens.firstIndex { $0.contains(p) }
    }
}
