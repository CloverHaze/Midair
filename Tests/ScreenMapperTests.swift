import XCTest
@testable import Midair

final class ScreenMapperTests: XCTestCase {
    // Layouts are given as Cocoa frames (bottom-left origin), primary first, as NSScreen reports them.

    private let laptop = CGRect(x: 0, y: 0, width: 1512, height: 982)

    func testCocoaToCGConversion() {
        // External display above the laptop: Cocoa y = 982 (above), CG y negative (above).
        let layout = ScreenLayout.fromCocoa([laptop, CGRect(x: -200, y: 982, width: 1920, height: 1080)])
        XCTAssertEqual(layout.screens[0], CGRect(x: 0, y: 0, width: 1512, height: 982))
        XCTAssertEqual(layout.screens[1], CGRect(x: -200, y: -1080, width: 1920, height: 1080))
        XCTAssertEqual(layout.cocoaPoint(fromCG: CGPoint(x: 10, y: 0)), CGPoint(x: 10, y: 982))
    }

    func testSingleScreenCornersAndCenter() {
        let m = ScreenMapper(layout: .fromCocoa([laptop]))
        XCTAssertEqual(m.map(SIMD2(0, 0)), CGPoint(x: 0, y: 0))
        XCTAssertEqual(m.map(SIMD2(1, 1)), CGPoint(x: 1511, y: 981), "max edge is exclusive")
        XCTAssertEqual(m.map(SIMD2(0.5, 0.5)), CGPoint(x: 756, y: 491))
        XCTAssertEqual(m.map(SIMD2(-3, 7)), CGPoint(x: 0, y: 981), "out-of-range input clamps")
    }

    func testVerticalStack() {
        // Same-width external directly above the laptop.
        let layout = ScreenLayout.fromCocoa([laptop, CGRect(x: 0, y: 982, width: 1512, height: 982)])
        let m = ScreenMapper(layout: layout)
        XCTAssertEqual(m.screenIndex(containing: m.map(SIMD2(0.5, 0.25))), 1, "top half → upper screen")
        XCTAssertEqual(m.screenIndex(containing: m.map(SIMD2(0.5, 0.75))), 0, "bottom half → laptop")
        assertCoversAllScreens(layout)
    }

    func testOffsetPortraitMonitor() {
        // Portrait 1080×1920 to the right of the laptop, top 400 pt above the laptop's top.
        let portrait = CGRect(x: 1512, y: 982 + 400 - 1920, width: 1080, height: 1920)
        let layout = ScreenLayout.fromCocoa([laptop, portrait])
        let m = ScreenMapper(layout: layout)
        // Top-left of the bounding box is a gap above the laptop: pulled onto a real screen.
        let p = m.map(SIMD2(0, 0))
        XCTAssertNotNil(m.screenIndex(containing: p))
        XCTAssertEqual(p, CGPoint(x: 0, y: 0), "nearest real point is the laptop's top-left")
        assertCoversAllScreens(layout)
    }

    func testLaptopBelowWiderExternal() {
        // Main display is a wide external (primary); laptop sits centered below it.
        let external = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        let below = CGRect(x: 524, y: -982, width: 1512, height: 982)
        let layout = ScreenLayout.fromCocoa([external, below])
        XCTAssertEqual(layout.screens[1], CGRect(x: 524, y: 1440, width: 1512, height: 982))
        let m = ScreenMapper(layout: layout)
        // Bottom-left corner of the box is empty: clamps to the laptop's bottom-left area.
        let p = m.map(SIMD2(0, 1))
        XCTAssertEqual(m.screenIndex(containing: p), 1)
        XCTAssertEqual(p, CGPoint(x: 524, y: 2421))
        assertCoversAllScreens(layout)
    }

    /// A Retina laptop (2× scale) next to a 1× external: layouts are in points, so scale doesn't
    /// matter, but the screens differ in size and height alignment.
    func testMismatchedScalesAndSizes() {
        let external1x = CGRect(x: -1920, y: -300, width: 1920, height: 1200)
        let layout = ScreenLayout.fromCocoa([laptop, external1x])
        let m = ScreenMapper(layout: layout)
        XCTAssertEqual(m.bounds, CGRect(x: -1920, y: 0, width: 3432, height: 1282)) // external spans CG y 82…1282
        XCTAssertEqual(m.screenIndex(containing: m.map(SIMD2(0.1, 0.5))), 1)
        XCTAssertEqual(m.screenIndex(containing: m.map(SIMD2(0.9, 0.5))), 0)
        assertCoversAllScreens(layout)
    }

    func testThreeScreensWithGaps() {
        let layout = ScreenLayout.fromCocoa([
            laptop,
            CGRect(x: -1080, y: -500, width: 1080, height: 1920),   // portrait left, hanging low
            CGRect(x: 1512, y: 600, width: 2560, height: 1440),      // wide right, raised
        ])
        assertCoversAllScreens(layout)
    }

    func testEmptyLayoutFallsBack() {
        let m = ScreenMapper(layout: ScreenLayout(screens: [], primaryHeight: 0))
        XCTAssertNotNil(m.screenIndex(containing: m.map(SIMD2(0.5, 0.5))))
    }

    /// Exhaustive grid: every mapped point is on a real screen, and every screen is reachable.
    private func assertCoversAllScreens(_ layout: ScreenLayout, file: StaticString = #filePath, line: UInt = #line) {
        let m = ScreenMapper(layout: layout)
        var reached = Set<Int>()
        let n = 120
        for i in 0...n {
            for j in 0...n {
                let p = m.map(SIMD2(Float(i) / Float(n), Float(j) / Float(n)))
                guard let idx = m.screenIndex(containing: p) else {
                    return XCTFail("(\(i), \(j)) → \(p) is off-screen", file: file, line: line)
                }
                reached.insert(idx)
            }
        }
        XCTAssertEqual(reached, Set(layout.screens.indices), "every screen must be reachable", file: file, line: line)
    }
}
