import SwiftUI

// Anchor the outer tiles to the same edges as a pair of Mac screenshots.
private enum PhoneRow {
  static let width = InboxLayout.rowWidth
  static let stripGap: CGFloat = 8
  static let stripWidth = (width - stripGap * 5) / 6
  static let stripHeight: CGFloat = 107
  static let tileWidth: CGFloat = 82
  static let tileHeight: CGFloat = 179
  static let columnGap = (width - 3 * tileWidth) / 2
  static let rowGap: CGFloat = 10
  static let gridHeight = tileHeight * 2 + rowGap
}

// Reuse the same six views while moving between a strip and the first two grid rows.
private struct BatchFaces: View, Animatable {
  @ObservedObject var m: Model
  let batch: Batch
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
    let hasSecondRow = batch.shots.count > 3
    let p = hasSecondRow ? ease((progress - 0.27) / 0.73) : progress
    let h = PhoneRow.stripHeight + (PhoneRow.tileHeight - PhoneRow.stripHeight) * p
    let w = PhoneRow.stripWidth + (PhoneRow.tileWidth - PhoneRow.stripWidth) * p
    let growth = (PhoneRow.gridHeight - PhoneRow.stripHeight) * progress
    let nextRow = hasSecondRow ? growth - (h - PhoneRow.stripHeight) : 0
    let compact = p < 0.99 || m.expandedBatchID != batch.id
    ZStack(alignment: .topLeading) {
      ForEach(Array(batch.shots.prefix(6).enumerated()), id: \.element.id) { index, shot in
        let x = PhoneRow.stripWidth / 2 + (PhoneRow.stripWidth + PhoneRow.stripGap) * CGFloat(index)
        let targetX =
          PhoneRow.tileWidth / 2 + (PhoneRow.tileWidth + PhoneRow.columnGap) * CGFloat(index % 3)
        let y = index < 3 ? 0 : nextRow
        Thumb(m: m, items: [shot], w: w, h: h, filmstrip: compact)
          .overlay(alignment: .bottom) {
            if index == 5 && batch.shots.count > 6 {
              Text("+\(batch.shots.count - 6)").font(.system(size: 11, weight: .semibold))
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
          .position(x: x + (targetX - x) * p, y: h / 2 + y)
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

  static func age(_ time: Date, at now: Date) -> String {
    let minutes = Int(now.timeIntervalSince(time) / 60)
    if minutes < 1 { return "Just now" }
    if minutes < 60 { return "\(minutes) min ago" }
    if minutes < 1440 { return "\(minutes / 60) hr ago" }
    return time.formatted(.dateTime.month(.abbreviated).day())
  }

  private var macFaces: some View {
    let columns = open ? 2 : min(3, count)
    let gap = InboxLayout.macGap
    let width = (InboxLayout.rowWidth - gap * CGFloat(columns - 1)) / CGFloat(columns)
    return LazyVGrid(
      columns: Array(repeating: GridItem(.fixed(width), spacing: gap), count: columns), spacing: gap
    ) {
      ForEach(batch.shots.prefix(open ? count : columns)) { shot in
        let h = open ? m.tileSize(shot, count: count).height : min(88, max(60, width / m.ratio(shot)))
        Thumb(m: m, items: [shot], w: width, h: h, filmstrip: !open)
          .overlay(alignment: .bottomTrailing) {
            if !open && count > columns && shot.id == batch.shots[columns - 1].id {
              Text("+\(count - columns)").font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white).padding(.horizontal, 5).frame(height: 18)
                .background(.black.opacity(0.64), in: Capsule()).padding(4)
                .overlay {
                  if !m.choosing {
                    Grab(shots: batch.shots, drop: { m.dropped(batch.shots, $0) }, action: toggle)
                      .accessibilityLabel("Show all \(count) screenshots")
                  }
                }
            }
          }
      }
    }.frame(width: InboxLayout.rowWidth)
  }

  var body: some View {
    let available = m.panelHeight - 59 - (m.choosing ? 44 : 0)
    let expandedHeight = 31 + (batch.phone
      ? (count > 3 ? PhoneRow.gridHeight : PhoneRow.tileHeight)
      : CGFloat((count + 1) / 2) * 187)
    VStack(spacing: 0) {
      header.padding(.bottom, 5)
      if batch.phone {
        // Let the scroll view animate one height change, not a relayout on every frame.
        BatchFaces(m: m, batch: batch, toggle: toggle, progress: open ? 1 : 0)
          .frame(
            width: PhoneRow.width,
            height: open
              ? (count > 3 ? PhoneRow.gridHeight : PhoneRow.tileHeight) : PhoneRow.stripHeight)
        if open && count > 6 {
          LazyVGrid(
            columns: Array(
              repeating: GridItem(.fixed(PhoneRow.tileWidth), spacing: PhoneRow.columnGap), count: 3),
            spacing: PhoneRow.rowGap
          ) {
            ForEach(batch.shots.dropFirst(6)) { shot in
              Thumb(m: m, items: [shot], w: PhoneRow.tileWidth, h: PhoneRow.tileHeight)
            }
          }.frame(width: PhoneRow.width).padding(.top, PhoneRow.rowGap).transition(.opacity)
        }
      } else {
        macFaces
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
          y: 7
        )
        .opacity(open && count >= 4 ? 0 : 1)
      }
    }
  }
}
