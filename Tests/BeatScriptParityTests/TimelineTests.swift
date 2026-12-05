import BeatScriptEngine
import XCTest

@testable import BeatScriptUI

/// The read-only Timeline (docs/TIMELINE.md §4 "Parity"): the `timeline` report through the engine, laid out in bars.
/// The `TimelineFixtures/*.report.json` are beatscript.app's own `/api/check` answers for the texts beside them, so the
/// engine's report and the site's are held to one shape.
final class TimelineTests: XCTestCase {
  static var res: URL { Bundle.module.resourceURL! }

  /// TimelineFixtures/: committed (the texts and beatscript.app's reports of them).
  func fixture(_ name: String) throws -> String {
    try String(contentsOf: Self.res.appendingPathComponent("TimelineFixtures/\(name)"), encoding: .utf8)
  }

  /// The engine's own examples, which the engine build puts in Fixtures/ (ignored, made at the pin).
  func example(_ name: String) throws -> String {
    try String(contentsOf: Self.res.appendingPathComponent("Fixtures/beatscript-examples/\(name).beatscript"), encoding: .utf8)
  }

  // MARK: the site's report

  func testTheSitesReportDecodesAndLaysOut() throws {
    let r = try XCTUnwrap(TimelineReport.decode(try fixture("arrange-in-eight-lines.report.json")))
    let t = TimelineLayout(report: r, text: try fixture("arrange-in-eight-lines.beatscript"))
    XCTAssertTrue(t.finite)
    XCTAssertEqual(t.bars, 32)
    XCTAssertEqual(t.sections.map(\.name).first, "groove")
    XCTAssertEqual(t.sections.count, 8)
    XCTAssertEqual(t.rows.map(\.id), ["A.kick", "A.hihat", "B.arp"])
    XCTAssertEqual(t.rows.map(\.label), ["A·kick", "A·hihat", "B·arp·bright-pluck"])
    XCTAssertEqual(t.rows[0].blocks.count, 8)
    XCTAssertEqual(t.rows[0].blocks[1].start, 4)
    XCTAssertEqual(t.rows[0].blocks[1].bars, 4)
    XCTAssertEqual(t.rows[2].blocks[0].label, "arp syn_arp inst=bright-pluck vel=70..100")
    XCTAssertFalse(t.rows.flatMap(\.blocks).contains { $0.isPrivate })
  }

  func testAPrivateClipIsALabelledPlaceholder() throws {
    let text = try fixture("private-clip-demo.beatscript")
    XCTAssertEqual(TimelineLayout.privateSamples(in: text), ["vox_a"])
    let r = try XCTUnwrap(TimelineReport.decode(try fixture("private-clip-demo.report.json")))
    XCTAssertEqual(r.restricted, true)
    let t = TimelineLayout(report: r, text: text)
    let row = try XCTUnwrap(t.rows.first { $0.id == "row.vox_a" })
    XCTAssertEqual(row.kind, "audio")
    XCTAssertEqual(row.blocks.count, 1)
    XCTAssertTrue(row.blocks[0].isPrivate)
    XCTAssertEqual(row.blocks[0].label, "vox_a · private")
    XCTAssertEqual(row.blocks[0].start, 8)
    XCTAssertEqual(row.blocks[0].bars, 8)
    // a public sample is drawn as itself
    let open = text.replacingOccurrences(of: "license restricted-private", with: "license CC0-1.0")
    XCTAssertFalse(TimelineLayout(report: r, text: open).rows.flatMap(\.blocks).contains { $0.isPrivate })
  }

  // MARK: the engine's report (the FFI the app calls)

  func testTheEnginesReportHasTheTimeline() throws {
    for name in ["arrange-in-eight-lines", "hand-proghouse-124", "trance-138", "markers-demo"] {
      let text = try example(name)
      let r = try XCTUnwrap(TimelineReport.decode(beatscriptCheckReport(text: text)), name)
      XCTAssertTrue(r.ok, name)
      let tl = try XCTUnwrap(r.timeline, "\(name): no timeline in the engine's report")
      XCTAssertFalse(tl.lanes.isEmpty, name)
      XCTAssertEqual(r.cid, beatscriptCid(text: text), "\(name): the report's CID is the program's")
      let t = TimelineLayout(report: r, text: text)
      XCTAssertGreaterThan(t.bars, 0, name)
      for row in t.rows {
        for c in row.blocks {
          XCTAssertGreaterThanOrEqual(c.start, 0, name)
          XCTAssertLessThanOrEqual(c.start + c.bars, t.bars, "\(name) \(row.id): a block past the end")
        }
      }
    }
  }

  func testTheEngineAndTheSiteDrawTheSameTimeline() throws {
    let text = try fixture("arrange-in-eight-lines.beatscript")
    let engine = try XCTUnwrap(TimelineReport.decode(beatscriptCheckReport(text: text)))
    let site = try XCTUnwrap(TimelineReport.decode(try fixture("arrange-in-eight-lines.report.json")))
    XCTAssertEqual(TimelineLayout(report: engine, text: text), TimelineLayout(report: site, text: text))
  }

  func testTheEngineMarksAPrivateClip() throws {
    let text = try fixture("private-clip-demo.beatscript")
    let r = try XCTUnwrap(TimelineReport.decode(beatscriptCheckReport(text: text)))
    XCTAssertTrue(r.ok)
    let t = TimelineLayout(report: r, text: text)
    XCTAssertEqual(t.rows.first { $0.id == "row.vox_a" }?.blocks.first?.label, "vox_a · private")
  }

  func testATextThatDoesNotCheckHasNoLayout() {
    let r = TimelineReport.decode(beatscriptCheckReport(text: "deck A: kick x ~ x ~\nbogus line here\n"))
    XCTAssertEqual(r?.ok, false)
  }

  // MARK: the playhead

  func testThePlayheadFollowsTheSongBar() throws {
    let r = try XCTUnwrap(TimelineReport.decode(try fixture("arrange-in-eight-lines.report.json")))
    let t = TimelineLayout(report: r, text: try fixture("arrange-in-eight-lines.beatscript"))
    XCTAssertNil(t.playhead(running: false, songBar: 3, bar: 2, barFrac: 0.5))
    XCTAssertEqual(t.playhead(running: true, songBar: 1, bar: 0, barFrac: 0), 0)
    XCTAssertEqual(t.playhead(running: true, songBar: 6, bar: 5, barFrac: 0.5), 5.5)
    XCTAssertEqual(t.playhead(running: true, songBar: 40, bar: 39, barFrac: 0.5), 32, "held at the end")
    XCTAssertEqual(t.section(at: 5.5)?.name, "groove@2")
    XCTAssertEqual(t.now(at: 5.5).map { $0.cell?.section }, ["groove@2", "groove@2", "groove@2"])
  }

  func testAProgramThatPlaysOnWrapsTheWindow() throws {
    let text = try example("hand-proghouse-124")
    let r = try XCTUnwrap(TimelineReport.decode(beatscriptCheckReport(text: text)))
    let t = TimelineLayout(report: r, text: text)
    XCTAssertFalse(t.finite)
    XCTAssertEqual(t.bars, Double(TimelineLayout.openWindow))
    // its parts play the whole time: one block across the window
    XCTAssertTrue(t.rows.filter { $0.kind == "part" }.allSatisfy { $0.blocks.first?.bars == t.bars })
    XCTAssertEqual(t.playhead(running: true, songBar: nil, bar: 17, barFrac: 0.25), 1.25)
    // its control lines are chips on lanes of their own, repeated `every N bars` inside the window
    let ctl = t.rows.filter { $0.kind == "control" }
    XCTAssertFalse(ctl.isEmpty)
  }
}
