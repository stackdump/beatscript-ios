import SwiftUI

/// The Timeline as the screen shows it: the lanes when the window is landscape, else the compact fallback with its
/// "Rotate for timeline" hint. The shape is the window's (Split View and Slide Over size it), never the device's
/// orientation, and nothing forces a rotation (iPadOS multitasking ignores orientation locks).
struct TimelinePane: View {
  var layout: TimelineLayout
  var playhead: Double?
  var follow: Bool
  var landscape: Bool
  var maxHeight: CGFloat

  static func isLandscape(_ size: CGSize) -> Bool { size.width > size.height }

  /// The lanes' own height: the section strip and one row per lane.
  static func height(_ layout: TimelineLayout) -> CGFloat {
    TimelineView.stripHeight + TimelineView.laneHeight * CGFloat(max(layout.rows.count, 1)) + 4
  }

  var body: some View {
    if landscape {
      TimelineView(layout: layout, playhead: playhead, follow: follow)
        .frame(height: min(Self.height(layout), maxHeight))
    } else {
      TimelineCompact(layout: layout, playhead: playhead)
    }
  }
}

/// The read-only Timeline, drawn for landscape (Matt, 2026-12-05): a section strip, one lane per deck part with its
/// label at the left (target·role·inst), blocks labelled with their pattern, chips as markers, and a 2 pt accent
/// playhead that follows the running program. The look matches the web and Android views. Scrolling is the only
/// gesture: nothing here edits the program.
struct TimelineView: View {
  var layout: TimelineLayout
  var playhead: Double?
  var follow: Bool

  static let laneHeight: CGFloat = 30
  static let stripHeight: CGFloat = 22
  static let labelWidth: CGFloat = 120
  static let minBarWidth: CGFloat = 18

  @State private var position = ScrollPosition(x: 0)
  @State private var page = -1

  var body: some View {
    GeometryReader { g in
      let w = max(1, g.size.width - Self.labelWidth)
      let ppb = max(w / CGFloat(max(layout.bars, 1)), Self.minBarWidth)
      let contentWidth = ppb * CGFloat(layout.bars)
      let height = Self.stripHeight + Self.laneHeight * CGFloat(max(layout.rows.count, 1))
      ScrollView(.vertical) {
        HStack(alignment: .top, spacing: 0) {
          TimelineLabels(layout: layout)
          ScrollView(.horizontal) {
            TimelineLanes(layout: layout, ppb: ppb, playhead: playhead)
          }
          .scrollIndicators(.visible)
          .scrollPosition($position)
          .onChange(of: playhead) { _, p in followPage(p, ppb: ppb, visible: w, content: contentWidth) }
        }
        .frame(height: height, alignment: .top)
      }
    }
    .background(Palette.background)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("timeline")
  }

  /// Follow turns the page when the playhead leaves the three quarters of the view it is in: the lanes hold still
  /// while they are read.
  private func followPage(_ p: Double?, ppb: CGFloat, visible: CGFloat, content: CGFloat) {
    guard follow, let p, content > visible else { return }
    let span = visible * 0.75
    let n = Int((CGFloat(p) * ppb) / span)
    guard n != page else { return }
    page = n
    withAnimation(.easeInOut(duration: 0.25)) {
      position.scrollTo(x: min(CGFloat(n) * span, content - visible))
    }
  }
}

/// The lane labels, beside the lanes (they stay put while the lanes scroll).
struct TimelineLabels: View {
  var layout: TimelineLayout

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(layout.finite ? "\(Int(layout.bars)) bars" : "plays on")
        .font(.caption2).foregroundStyle(Palette.dim)
        .frame(width: TimelineView.labelWidth - 8, height: TimelineView.stripHeight, alignment: .leading)
        .padding(.leading, 8)
      ForEach(layout.rows) { r in
        Text(r.label)
          .font(.caption2.monospaced()).lineLimit(1).truncationMode(.middle)
          .foregroundStyle(r.kind == "control" ? Palette.dim : Palette.text)
          .frame(width: TimelineView.labelWidth - 8, height: TimelineView.laneHeight, alignment: .leading)
          .padding(.leading, 8)
      }
    }
    .background(Palette.panel)
  }
}

/// The lanes at `ppb` points a bar with the playhead over them: the scrolled content (no scrolling of its own).
struct TimelineLanes: View {
  var layout: TimelineLayout
  var ppb: CGFloat
  var playhead: Double?

  var body: some View {
    let height = TimelineView.stripHeight + TimelineView.laneHeight * CGFloat(max(layout.rows.count, 1))
    ZStack(alignment: .topLeading) {
      TimelineCanvas(layout: layout, ppb: ppb)
        .frame(width: ppb * CGFloat(layout.bars), height: height)
      if let p = playhead {
        Rectangle().fill(Palette.accent)
          .frame(width: 2, height: height)
          .offset(x: CGFloat(p) * ppb - 1)
          .accessibilityIdentifier("timeline-playhead")
          .accessibilityValue(String(format: "%.2f", p))
      }
    }
  }
}

/// The lanes, blocks and chips, drawn once per layout (the playhead is a view above it).
struct TimelineCanvas: View {
  var layout: TimelineLayout
  var ppb: CGFloat

  static let audio = Color(red: 0.31, green: 0.70, blue: 0.75)

  var body: some View {
    Canvas { ctx, size in
      let strip = TimelineView.stripHeight
      let lane = TimelineView.laneHeight
      // the section strip: one band per section, alternating shade
      for (i, s) in layout.sections.enumerated() {
        let r = CGRect(x: CGFloat(s.start) * ppb, y: 0, width: CGFloat(s.bars) * ppb, height: strip - 2)
        ctx.fill(Path(r), with: .color(i % 2 == 0 ? Palette.panel : Palette.panel.opacity(0.6)))
        ctx.stroke(Path(CGRect(x: r.minX, y: 0, width: 0.5, height: size.height)), with: .color(Palette.dim.opacity(0.35)))
        draw(&ctx, s.name, in: r.insetBy(dx: 4, dy: 0), color: Palette.text, size: 11, weight: .semibold)
      }
      if layout.sections.isEmpty {
        let r = CGRect(x: 0, y: 0, width: size.width, height: strip - 2)
        ctx.fill(Path(r), with: .color(Palette.panel))
      }
      // bar lines every 4 bars
      var b = 0.0
      while b < layout.bars {
        let x = CGFloat(b) * ppb
        ctx.fill(Path(CGRect(x: x, y: strip, width: 0.5, height: size.height - strip)), with: .color(Palette.dim.opacity(0.18)))
        b += 4
      }
      for (i, row) in layout.rows.enumerated() {
        let y = strip + CGFloat(i) * lane
        if i % 2 == 1 {
          ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: lane)), with: .color(Palette.panel.opacity(0.35)))
        }
        for c in row.blocks {
          let r = CGRect(x: CGFloat(c.start) * ppb + 1, y: y + 3, width: max(CGFloat(c.bars) * ppb - 2, 2), height: lane - 6)
          let shape = Path(roundedRect: r, cornerRadius: 4)
          if c.isPrivate {
            ctx.stroke(shape, with: .color(Palette.dim), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            draw(&ctx, c.label, in: r.insetBy(dx: 6, dy: 0), color: Palette.dim, size: 10, weight: .regular)
          } else {
            let tint = c.isAudio ? Self.audio : Palette.accent
            ctx.fill(shape, with: .color(tint.opacity(0.22)))
            ctx.stroke(shape, with: .color(tint.opacity(0.75)), lineWidth: 1)
            draw(&ctx, c.label, in: r.insetBy(dx: 6, dy: 0), color: Palette.text, size: 10, weight: .regular)
          }
        }
        for m in row.chips {
          let x = CGFloat(m.at) * ppb
          let d = Path { p in
            p.move(to: CGPoint(x: x, y: y + lane / 2 - 5))
            p.addLine(to: CGPoint(x: x + 5, y: y + lane / 2))
            p.addLine(to: CGPoint(x: x, y: y + lane / 2 + 5))
            p.addLine(to: CGPoint(x: x - 5, y: y + lane / 2))
            p.closeSubpath()
          }
          ctx.fill(d, with: .color(Palette.dim.opacity(m.isRepeat ? 0.4 : 0.9)))
          if !m.isRepeat {
            draw(&ctx, m.label, in: CGRect(x: x + 8, y: y, width: 220, height: lane), color: Palette.dim, size: 10, weight: .regular)
          }
        }
      }
    }
  }

  private func draw(_ ctx: inout GraphicsContext, _ s: String, in r: CGRect, color: Color, size: CGFloat, weight: Font.Weight) {
    guard r.width > 12 else { return }
    let t = ctx.resolve(Text(s).font(.system(size: size, weight: weight, design: .monospaced)).foregroundColor(color))
    var c = ctx
    c.clip(to: Path(r))
    c.draw(t, at: CGPoint(x: r.minX, y: r.midY), anchor: .leading)
  }
}

/// Portrait: the Timeline is meant for landscape, and iPadOS multitasking ignores orientation locks, so portrait
/// gets this compact fallback (the section strip with the playhead, and what each lane plays now) under a
/// "Rotate for timeline" hint, never a forced rotation.
struct TimelineCompact: View {
  var layout: TimelineLayout
  var playhead: Double?

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 6) {
        Image(systemName: "rectangle.landscape.rotate")
        Text("Rotate for timeline")
        Spacer()
        if let p = playhead, let s = layout.section(at: p) { Text(s.name).foregroundStyle(Palette.text) }
      }
      .font(.caption).foregroundStyle(Palette.dim)
      .accessibilityIdentifier("timeline-rotate-hint")
      GeometryReader { g in
        let ppb = g.size.width / CGFloat(max(layout.bars, 1))
        ZStack(alignment: .leading) {
          ForEach(Array(layout.sections.enumerated()), id: \.offset) { i, s in
            Rectangle().fill(i % 2 == 0 ? Palette.panel : Palette.panel.opacity(0.6))
              .frame(width: max(CGFloat(s.bars) * ppb - 1, 1))
              .offset(x: CGFloat(s.start) * ppb)
          }
          if let p = playhead {
            Rectangle().fill(Palette.accent).frame(width: 2).offset(x: CGFloat(p) * ppb - 1)
          }
        }
      }
      .frame(height: 8)
      let now = layout.now(at: playhead ?? 0)
      ForEach(now.prefix(6), id: \.row.id) { item in
        HStack(spacing: 8) {
          Text(item.row.label).font(.caption2.monospaced()).foregroundStyle(Palette.dim)
            .frame(width: 110, alignment: .leading).lineLimit(1)
          Text(item.cell?.label ?? "–").font(.caption2.monospaced()).lineLimit(1)
            .foregroundStyle(item.cell?.isPrivate == true ? Palette.dim : Palette.text)
        }
      }
      if now.count > 6 { Text("+\(now.count - 6) more lanes").font(.caption2).foregroundStyle(Palette.dim) }
    }
    .padding(.horizontal, 16).padding(.vertical, 8)
    .background(Palette.background)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("timeline-compact")
  }
}
