import SwiftUI

private enum PhoneRow {
  static let width = InboxLayout.rowWidth
  static let stripGap: CGFloat = 8
  static let stripWidth = (width - stripGap * 5) / 6
  // As tall as the tallest photo needs, so a strip of short ones leaves no hole under its title.
  static func stripHeight(_ rows: [PhotoRow]) -> CGFloat {
    let ratio = rows.flatMap { row in row.widths.map { $0 / row.height } }.min() ?? 0.46
    return min(107, max(62, stripWidth / ratio))
  }
}

// Reuse the same views while moving between the strip and the first rows of the open group.
private struct BatchFaces: View, Animatable {
  @ObservedObject var m: Model
  let batch: Batch
  let frames: [CGRect]  // Where each photo sits once the group is open.
  let strip: CGFloat
  let toggle: () -> Void
  var progress: CGFloat
  var animatableData: CGFloat {
    get { progress }
    set { progress = newValue }
  }
  private func ease(_ fraction: CGFloat) -> CGFloat {
    let t = min(1, max(0, fraction))
    return t * t * (1.5 - 0.5 * t)
  }
  var body: some View {
    // Separate vertically before crossing columns, and reverse that path on collapse.
    let p = (frames.last?.minY ?? 0) > 0 ? ease((progress - 0.27) / 0.73) : progress
    let compact = p < 0.99 || m.expandedBatchID != batch.id
    let more = batch.shots.count - 6
    ZStack(alignment: .topLeading) {
      ForEach(Array(batch.shots.prefix(frames.count).enumerated()), id: \.element.id) { index, shot in
        // The strip holds six. The rest of the last row comes out from under the sixth.
        if index < 6 || progress > 0 {
          let to = frames[index]
          let x = (PhoneRow.stripWidth + PhoneRow.stripGap) * CGFloat(min(index, 5))
          let w = PhoneRow.stripWidth + (to.width - PhoneRow.stripWidth) * p
          let h = strip + (to.height - strip) * p
          Thumb(
            m: m, items: [shot], w: w, h: h, filmstrip: compact
          )
          .opacity(index < 6 ? 1 : p)
          .overlay(alignment: .bottom) {
            if index == 5 && more > 0 {
              Text("+\(more)").font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white).padding(.horizontal, 5).frame(height: 18)
                .background(.black.opacity(0.64), in: Capsule()).padding(.bottom, 5)
                .opacity(1 - p)
                .overlay {
                  if compact && !m.choosing {
                    Grab(shots: batch.shots, drop: { m.dropped(batch.shots, $0) }, action: toggle)
                      .accessibilityLabel("Show all \(batch.shots.count) screenshots")
                  }
                }
            }
          }
          .position(x: x + (to.minX - x) * p + w / 2, y: to.minY * progress + h / 2)
          .zIndex(index < 6 ? 1 : 0)
        }
      }
    }
  }
}

struct InboxBatch: View {
  @ObservedObject var m: Model
  let batch: Batch
  let showDivider: Bool
  let onToggle: (Bool) -> Void
  @State private var needsScroll = true
  private func toggle() { onToggle(needsScroll) }
  @State private var hoveringTitle = false
  private var overTitle: Bool { hoveringTitle || m.demonstratingDrag }
  @State private var overCopy = false
  @State private var overArrow = false
  var open: Bool { m.expandedBatchID == batch.id }
  var count: Int { batch.shots.count }

  private var title: some View {
    HStack(spacing: 7) {
      VStack(spacing: 2.5) {
        ForEach(0..<3, id: \.self) { _ in
          HStack(spacing: 2.5) {
            ForEach(0..<2, id: \.self) { _ in
              Circle().fill(.black.opacity(0.54)).frame(width: 2.5, height: 2.5)
            }
          }
        }
      }
      ZStack(alignment: .leading) {
        Text("\(count) screenshots").opacity(overTitle ? 0 : 1)
        Text("Drag all \(count)").opacity(overTitle ? 1 : 0)
      }.font(.system(size: 13, weight: .semibold)).fixedSize()
    }
    .padding(.horizontal, 8).frame(height: 26)
    .background(.white.opacity(overTitle ? 0.64 : 0), in: Capsule())
    .overlay {
      Grab(shots: batch.shots, showHand: true, drop: { m.dropped(batch.shots, $0) }, action: toggle)
        .accessibilityLabel("\(count) screenshots")
        .accessibilityHint("Drag the whole batch or click to \(open ? "collapse" : "expand")")
    }
    .onHover { inside in withAnimation(m.small) { hoveringTitle = inside } }
    .padding(.leading, -8)
  }

  private var header: some View {
    HStack(spacing: 6) {
      title
      if !open, let time = batch.receivedAt {
        TimelineView(.periodic(from: time, by: 60)) { tick in
          Text(Self.age(time, at: tick.date))
            .font(.system(size: 12)).foregroundStyle(.black.opacity(0.56))
            .lineLimit(1).transition(.opacity)
        }.transition(.opacity)
      }
      Spacer(minLength: 0)
      let copied = m.confirmed(batch.shots)
      HStack(spacing: 0) {
        Image(systemName: copied ? "checkmark" : "square.on.square")
          .font(.system(size: 13, weight: .medium)).frame(width: 15)
        Text(copied ? "Copied" : "Copy all").font(.system(size: 12.5, weight: .medium))
          .fixedSize().frame(width: open ? 52 : 0, alignment: .trailing)
          .clipped().opacity(open ? 1 : 0).accessibilityHidden(true)
      }.padding(.horizontal, 8).frame(height: 26)
        .background(.white.opacity(overCopy ? 0.65 : 0), in: Capsule())
        .overlay {
          Grab(shots: batch.shots, drop: { m.dropped(batch.shots, $0) }) { m.copy(batch.shots) }
        }.help("Copy all \(count) screenshots")
        .accessibilityLabel(copied ? "Copied" : "Copy all \(count) screenshots")
        .onHover { inside in withAnimation(m.small) { overCopy = inside } }
      Button(action: toggle) {
        Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
          .rotationEffect(.degrees(open ? 90 : 0)).frame(width: 25, height: 25)
          .background(.white.opacity(overArrow ? 0.65 : 0), in: Circle())
      }.buttonStyle(Tactile())
        .accessibilityLabel(open ? "Collapse batch" : "Expand batch")
        .accessibilityValue(open ? "Expanded" : "Collapsed")
        .onHover { inside in withAnimation(m.small) { overArrow = inside } }
        .padding(.trailing, -6)
    }.foregroundStyle(m.theme == .glacier ? GlacierGel.ink : .black.opacity(0.83))
      .frame(width: PhoneRow.width, height: 26)
  }

  private static func frames(_ rows: ArraySlice<PhotoRow>) -> [CGRect] {
    var y: CGFloat = 0
    return rows.flatMap { row in
      var x: CGFloat = 0
      let placed = row.widths.map { w in
        defer { x += w + PhotoRows.gap }
        return CGRect(x: x, y: y, width: w, height: row.height)
      }
      y += row.height + PhotoRows.gap
      return placed
    }
  }
  static func age(_ time: Date, at now: Date) -> String {
    let minutes = Int(now.timeIntervalSince(time) / 60)
    if minutes < 1 { return "Just now" }
    if minutes < 60 { return "\(minutes) min ago" }
    if minutes < 1440 { return "\(minutes / 60) hr ago" }
    return time.formatted(.dateTime.month(.abbreviated).day())
  }

  var body: some View {
    let available = m.panelHeight - 59 - (m.choosing ? 44 : 0)
    let rows = m.photoRows(batch.shots)
    // The rows that hold the strip's six photos move with it. Any others fade in below.
    let moving = 1 + (rows.indices.first { n in rows[...n].reduce(0) { $0 + $1.shots.count } >= min(6, count) } ?? 0)
    let frames = Self.frames(rows.prefix(moving))
    let strip = PhoneRow.stripHeight(rows)
    let opened = frames.map(\.maxY).max() ?? strip
    let expandedHeight = 31 + opened
    VStack(spacing: 0) {
      header.padding(.bottom, 5)
      // Let the scroll view animate one height change, not a relayout on every frame.
      BatchFaces(
        m: m, batch: batch, frames: frames, strip: strip, toggle: toggle, progress: open ? 1 : 0
      )
        .frame(width: PhoneRow.width, height: open ? opened : strip)
      if open && rows.count > moving {
        VStack(spacing: PhotoRows.gap) {
          ForEach(rows.dropFirst(moving)) { PhotoRowView(m: m, row: $0) }
        }.frame(width: PhoneRow.width).padding(.top, PhotoRows.gap).transition(.opacity)
      }
    }
    .frame(maxWidth: .infinity)
    // Keep the disclosure under the pointer when the expanded group already fits.
    .onGeometryChange(for: Bool.self) { proxy in
      let y = proxy.frame(in: .scrollView(axis: .vertical)).minY
      return y < 0 || y + expandedHeight > available - 8
    } action: {
      needsScroll = $0
    }
    .overlay(alignment: .bottom) {
      if showDivider {
        Rectangle().fill(.black.opacity(0.10)).frame(width: PhoneRow.width, height: 0.5).offset(
          y: 9
        )
        .opacity(open && count >= 4 ? 0 : 1)
      }
    }
  }
}
