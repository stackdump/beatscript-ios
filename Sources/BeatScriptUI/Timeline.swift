import Foundation

/// The read-only Timeline (stackdump/beatscript docs/TIMELINE.md §4 "Parity", §8.8): the program drawn from the
/// `timeline` report of `check` (beatscript-api `check_json`, through the engine's `beatscriptCheckReport`), as
/// sections, lanes and blocks, with a playhead that follows the running program. The tablet never edits: no
/// handles, no gestures beyond scrolling, no apply bar. Blocks are pattern placeholders (no waveforms on mobile
/// yet, open question 9.4), and a block of a private asset is a labelled placeholder, "name · private".
///
/// Everything here is pure (the report in, rows and rectangles in bars out), so the XCTests hold it without a
/// screen; `TimelineView` only draws it.
public struct TimelineReport: Decodable, Equatable, Sendable {
  public var ok: Bool
  public var cid: String?
  public var tempo: Double?
  public var songBars: Int?
  public var loops: Bool?
  public var restricted: Bool?
  public var sections: [Section]?
  public var timeline: Body?

  public struct Section: Decodable, Equatable, Sendable {
    public var name: String
    public var start: Int
    public var bars: Int
  }

  public struct Body: Decodable, Equatable, Sendable {
    public var lanes: [Lane]
    public var blocks: [Block]
    public var chips: [Chip]
  }

  public struct Lane: Decodable, Equatable, Sendable {
    public var id: String
    public var target: String
    public var role: String?
    public var inst: String?
    public var route: String?
    /// part | audio | control
    public var kind: String
  }

  public struct Block: Decodable, Equatable, Sendable {
    public var lane: String
    public var section: String
    public var play: Int
    public var start: Int
    /// 0: a line outside every section in a program that plays on with no end (it plays the whole time).
    public var bars: Int
    public var line: Int?
    /// The part as written, or (`let`) the call of the `let` / `def` that made it.
    public var text: String?
    public var `let`: String?
    public var sample: String?
    public var placed: Bool?
  }

  public struct Chip: Decodable, Equatable, Sendable {
    public var lane: String
    public var section: String?
    public var start: Double
    public var bars: Double?
    public var every: Int?
    public var text: String
    public var call: String
  }

  enum CodingKeys: String, CodingKey {
    case ok, cid, tempo, loops, restricted, sections, timeline
    case songBars = "song_bars"
  }

  /// `json`: the engine's `beatscriptCheckReport(text:)`. Nil when it is not a report.
  public static func decode(_ json: String) -> TimelineReport? {
    try? JSONDecoder().decode(TimelineReport.self, from: Data(json.utf8))
  }
}

/// The report laid out in bars: what the Timeline draws, row by row.
public struct TimelineLayout: Equatable, Sendable {
  public struct Row: Equatable, Sendable, Identifiable {
    public var id: String
    /// target·role·inst, as beatscript.app and the Android app label a lane.
    public var label: String
    public var kind: String
    public var blocks: [Cell]
    public var chips: [Mark]
  }

  public struct Cell: Equatable, Sendable {
    public var start: Double
    public var bars: Double
    public var label: String
    public var section: String
    /// A block of a private asset: drawn as a placeholder (a dashed outline), never a stand-in waveform.
    public var isPrivate: Bool
    public var isAudio: Bool
  }

  public struct Mark: Equatable, Sendable {
    public var at: Double
    public var label: String
    /// A repeat of an `every N bars` chip (drawn dimmer than the first).
    public var isRepeat: Bool
  }

  public struct Band: Equatable, Sendable {
    public var name: String
    public var start: Double
    public var bars: Double
  }

  /// The program's CID: the model matches it against the status's to draw the program that plays.
  public var cid: String?
  public var bars: Double
  /// The song has an end (song_bars): the playhead stops there. Otherwise it wraps on `bars`.
  public var finite: Bool
  public var sections: [Band]
  public var rows: [Row]

  /// The window drawn for a program that plays on with no sections and no end.
  public static let openWindow = 16

  public init(report: TimelineReport, text: String) {
    let tl = report.timeline ?? .init(lanes: [], blocks: [], chips: [])
    cid = report.cid
    let blockEnd = tl.blocks.map { $0.start + $0.bars }.max() ?? 0
    let songBars = report.songBars ?? 0
    finite = songBars > 0
    let total = finite ? songBars : max(blockEnd, Self.openWindow)
    bars = Double(total)
    sections = (report.sections ?? []).map { Band(name: $0.name, start: Double($0.start), bars: Double($0.bars)) }

    let priv = Self.privateSamples(in: text)
    var order: [String] = []
    var lanes: [String: TimelineReport.Lane] = [:]
    for l in tl.lanes where lanes[l.id] == nil {
      lanes[l.id] = l
      order.append(l.id)
    }
    // chips live on control lanes (ctl.master, ctl.control) that the lanes list does not carry
    for c in tl.chips where lanes[c.lane] == nil {
      let target = c.lane.split(separator: ".").last.map(String.init) ?? c.lane
      lanes[c.lane] = .init(id: c.lane, target: target, role: nil, inst: nil, route: nil, kind: "control")
      order.append(c.lane)
    }
    rows = order.compactMap { id in
      guard let lane = lanes[id] else { return nil }
      let cells = tl.blocks.filter { $0.lane == id }.map { b -> Cell in
        let whole = b.bars == 0
        let p = b.sample.map { priv.contains($0) } ?? false
        let label: String
        if let s = b.sample, p {
          label = "\(s) · private"
        } else {
          label = b.text ?? b.let ?? b.sample ?? ""
        }
        return Cell(
          start: whole ? 0 : Double(b.start), bars: whole ? Double(total) : Double(b.bars), label: label,
          section: b.section, isPrivate: p, isAudio: lane.kind == "audio")
      }
      var marks: [Mark] = []
      for c in tl.chips where c.lane == id {
        marks.append(Mark(at: c.start, label: c.text, isRepeat: false))
        if let n = c.every, n > 0 {
          var at = c.start + Double(n)
          while at < Double(total) {
            marks.append(Mark(at: at, label: c.text, isRepeat: true))
            at += Double(n)
          }
        }
      }
      return Row(id: id, label: Self.label(lane), kind: lane.kind, blocks: cells, chips: marks)
    }
  }

  static func label(_ l: TimelineReport.Lane) -> String {
    [l.target, l.role, l.inst].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "·")
  }

  /// The samples the text declares private (`sample NAME from "sha256:…" license restricted-private`): their assets
  /// are not on this device (BTW-ASSETS.md), so their blocks stay labelled placeholders.
  public static func privateSamples(in text: String) -> Set<String> {
    var out = Set<String>()
    for raw in text.split(separator: "\n", omittingEmptySubsequences: true) {
      let line = raw.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first ?? raw
      let words = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
      guard words.count >= 2, words[0] == "sample" else { continue }
      if let i = words.firstIndex(of: "license"), i + 1 < words.count, words[i + 1].hasPrefix("restricted") {
        out.insert(String(words[1]))
      }
    }
    return out
  }

  /// Where the playhead is, in bars from the song's start, or nil when nothing plays.
  /// `songBar` is 1-based (the engine's status); without it (no sections) the program bar wraps on the window.
  public func playhead(running: Bool, songBar: Int?, bar: Int, barFrac: Double) -> Double? {
    guard running, bars > 0 else { return nil }
    let frac = min(max(barFrac, 0), 1)
    if let s = songBar, s > 0 { return min(Double(s - 1) + frac, bars) }
    let b = Double(bar) + frac
    return finite ? min(b, bars) : b.truncatingRemainder(dividingBy: bars)
  }

  /// The section the playhead is in.
  public func section(at bar: Double) -> Band? {
    sections.last { bar >= $0.start && bar < $0.start + $0.bars }
  }

  /// What each lane plays at `bar`: the portrait fallback lists these.
  public func now(at bar: Double) -> [(row: Row, cell: Cell?)] {
    rows.filter { $0.kind != "control" }.map { r in
      (r, r.blocks.last { bar >= $0.start && bar < $0.start + $0.bars })
    }
  }
}
