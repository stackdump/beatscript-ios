import SwiftUI
import XCTest

@testable import BeatScriptUI

/// The Timeline as the screen lays it out: landscape draws the lanes, portrait the compact fallback with "Rotate for
/// timeline". The choice follows the window's shape (Split View and Slide Over size it), so a window of that shape is
/// the test; nothing asks for a rotation. Each render is written as a PNG to the temporary directory (its path is
/// printed as TIMELINE_SNAPSHOT), for a person to look at.
@MainActor
final class TimelineLayoutTests: XCTestCase {
  func layout(_ name: String = "arrange-in-eight-lines") throws -> TimelineLayout {
    let url = Bundle.module.resourceURL!.appendingPathComponent("TimelineFixtures/\(name).beatscript")
    let text = try String(contentsOf: url, encoding: .utf8)
    return try XCTUnwrap(ScriptModel.layout(text))
  }

  @discardableResult
  func snapshot<V: View>(_ v: V, _ size: CGSize, _ name: String) throws -> URL {
    let r = ImageRenderer(content: v.frame(width: size.width, height: size.height).background(Palette.background))
    r.scale = 2
    #if canImport(UIKit)
      let data = try XCTUnwrap(r.uiImage?.pngData())
    #else
      let cg = try XCTUnwrap(r.cgImage)
      let data = try XCTUnwrap(NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]))
    #endif
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("timeline-\(name).png")
    try data.write(to: url)
    print("TIMELINE_SNAPSHOT \(name) \(url.path)")
    return url
  }

  func testTheWindowsShapeChoosesTheLayout() {
    XCTAssertTrue(TimelinePane.isLandscape(CGSize(width: 1133, height: 744)))
    XCTAssertFalse(TimelinePane.isLandscape(CGSize(width: 744, height: 1133)))
    // a narrow Split View window on a landscape iPad is portrait-shaped: the fallback
    XCTAssertFalse(TimelinePane.isLandscape(CGSize(width: 507, height: 744)))
  }

  func testLandscapeAndPortraitRender() throws {
    let t = try layout()
    XCTAssertEqual(TimelinePane.height(t), TimelineView.stripHeight + 3 * TimelineView.laneHeight + 4)
    // the landscape pane's content as drawn (ImageRenderer draws no ScrollView, so its parts side by side)
    func lanes(_ l: TimelineLayout, _ p: Double) -> some View {
      HStack(alignment: .top, spacing: 0) {
        TimelineLabels(layout: l)
        TimelineLanes(layout: l, ppb: (1133 - TimelineView.labelWidth) / CGFloat(l.bars), playhead: p)
      }
    }
    try snapshot(lanes(t, 5.5), CGSize(width: 1133, height: TimelinePane.height(t)), "landscape")
    try snapshot(TimelineCompact(layout: t, playhead: 5.5), CGSize(width: 744, height: 140), "portrait")
    let p = try layout("private-clip-demo")
    try snapshot(lanes(p, 10), CGSize(width: 1133, height: TimelinePane.height(p)), "private")
  }
}
