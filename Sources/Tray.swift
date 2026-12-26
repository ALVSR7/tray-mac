import AppKit
import SwiftUI

struct Tactile: ButtonStyle {
  @Environment(\.accessibilityReduceMotion) var reduced
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.contentShape(Capsule()).scaleEffect(
      configuration.isPressed && !reduced ? 0.92 : 1
    ).opacity(configuration.isPressed ? 0.7 : 1).animation(
      .easeOut(duration: 0.1), value: configuration.isPressed)
  }
}
struct SymbolButton: View {
  var icon: String
  var label: String
  var act: () -> Void
  var body: some View {
    Button(action: act) {
      Image(systemName: icon).font(.system(size: 12, weight: .semibold)).contentTransition(
        .symbolEffect(.replace)
      ).frame(width: 26, height: 26).foregroundStyle(.black.opacity(0.8)).background(
        .white.opacity(0.82), in: Circle()
      ).glassEffect(.regular.interactive(), in: .circle)
    }.buttonStyle(Tactile()).help(label).accessibilityLabel(label)
  }
}
struct Actions: View {
  @ObservedObject var m: Model
  let items: [Shot]
  let width: CGFloat
  let height: CGFloat
  var sticky: Int? = nil
  var checked: Bool { m.confirmed(items) }
  var narrow: Bool { width <= 82 }
  var body: some View {
    let compactBatch = sticky != nil && items.count > 1
    let phoneTile = items.count == 1 && items[0].phone && height >= 145 && width >= 76
    let actionWidth: CGFloat = phoneTile ? 67 : items.count > 1 ? 78 : narrow ? 58 : width <= 100 ? 71 : 86
    let actionHeight: CGFloat = phoneTile ? 31 : narrow || height < 82 ? 29 : width <= 100 ? 33 : 35
    let diameter: CGFloat = narrow || compactBatch ? 21 : 24
    let edge: CGFloat = narrow ? 5 : 6
    let aspect = m.ratio(items[0])
    let topInset = max(0, (height - width / aspect) / 2)
    let sideInset = max(0, (width - height * aspect) / 2)
    let insetX = min(edge + sideInset, max(edge, (width - diameter * 2 - 5) / 2))
    let insetY = min(
      (items[0].phone ? 10 : edge) + topInset, max(edge, (height - actionHeight) / 2 - diameter - 3)
    )
    let id = items[0].id
    let small = height < 104
    let scope = items.count > 1 ? "latest stack (\(items.count) images)" : "screenshot"
    ZStack(alignment: .topLeading) {
      ZStack {
        if checked {
          Image(systemName: "checkmark").font(.system(size: 14, weight: .semibold)).transition(
            .opacity)
        } else {
          HStack(spacing: compactBatch ? 3 : narrow ? 3.5 : 5) {
            Image(systemName: "square.on.square")
              .font(.system(size: compactBatch ? 10.5 : narrow ? 10.5 : 12.5, weight: .medium))
            Text(compactBatch ? "Copy \(items.count)" : items.count > 1 ? "Copy all" : "Copy").font(
              .system(
                size: compactBatch
                  ? 11 : items.count > 1 ? 12 : narrow ? 12 : (width <= 100 ? 14 : 15),
                weight: .medium))
          }.fixedSize().transition(.opacity)
        }
      }
      .foregroundStyle(Color.black.opacity(0.86))
      .frame(
        width: compactBatch ? min(width - 6, items.count > 9 ? 73 : 67) : actionWidth,
        height: compactBatch ? 29 : actionHeight
      )
      .background(.white.opacity(0.91), in: .capsule)
      .glassEffect(.regular, in: .capsule)
      .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
      .scaleEffect(m.pressed == id && !m.reduced ? 0.94 : 1)
      .opacity(m.pressed == id ? 0.83 : 1)
      .frame(
        width: min(width - 4, actionWidth + 8), height: small ? actionHeight : min(44, height - 36)
      )
      .allowsHitTesting(false)
      .accessibilityHidden(true)
      .overlay {
        Grab(
          shots: items,
          press: { down in
            withAnimation(.easeOut(duration: 0.095)) { m.pressed = down ? id : nil }
          }, drop: { m.dropped(items, $0) },
          modifiedClick: sticky == nil && items.count == 1
            ? { m.select(items[0], extending: $0) } : nil
        ) { m.copy(items) }.accessibilityLabel("Copy " + scope)
      }.frame(width: width, height: height)
      .offset(y: small ? max(0, edge + diameter + 4 + actionHeight / 2 - height / 2) : 0)
      Button {
        if let sticky { m.tuckAway(sticky) } else { m.dismiss(items) }
      } label: {
        Image(systemName: "xmark").font(.system(size: narrow ? 9 : 10.5, weight: .bold))
          .foregroundStyle(.black.opacity(0.84)).frame(width: diameter, height: diameter)
          .background(.white.opacity(0.9), in: Circle()).glassEffect(
            .regular.interactive(), in: .circle
          )
          .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
      }.buttonStyle(Tactile()).help("Dismiss " + scope).accessibilityLabel("Dismiss " + scope)
        .padding(.leading, insetX).padding(.top, insetY)
    }.frame(width: width, height: height)
      .transition(.opacity)
  }
}
// Draws a tile once and moves it as a single picture. Rounding, edging and shadowing every tile
// again on every frame made the Inbox drop frames while it scrolled.
private struct Flattened: ViewModifier {
  let on: Bool
  @ViewBuilder func body(content: Content) -> some View {
    if on { content.drawingGroup() } else { content }
  }
}
// Fit the edge to the image. Only extreme crops need extra space behind the controls.
private struct ShotSurface: View {
  let image: NSImage
  let w: CGFloat
  let h: CGFloat
  let radius: CGFloat
  let active: Bool
  let floating: Bool
  var selected = false
  var body: some View {
    let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
    let fit = min(w / image.size.width, h / image.size.height)
    let contentWidth = image.size.width * fit
    let contentHeight = image.size.height * fit
    let edgeOpacity: Double = active ? 0.53 : (floating ? 0.37 : 0.24)
    return Image(nsImage: image).resizable().interpolation(.high)
      .frame(width: contentWidth, height: contentHeight)
      .overlay(Color(white: 0.04).opacity(active ? 0.18 : 0))
      .clipShape(shape)
      .overlay {
        shape.strokeBorder(Color.black.opacity(floating ? 0.08 : 0.15), lineWidth: 0.5)
        shape.strokeBorder(Color.white.opacity(edgeOpacity), lineWidth: 1)
        if selected { shape.strokeBorder(actionBlue, lineWidth: 2) }
      }
      .compositingGroup()
      .shadow(color: .black.opacity(floating ? 0.15 : 0), radius: floating ? 0.8 : 0, y: 0.5)
      // One shadow in the Inbox, where every tile is redrawn as the list moves.
      .shadow(
        color: .black.opacity(floating ? 0.16 : 0.13), radius: floating ? 5 : 1.6,
        y: floating ? 2 : 0.8
      )
      .modifier(Flattened(on: !floating))
      .frame(width: w, height: h)
      .allowsHitTesting(false).accessibilityHidden(true)
  }
}

private struct SelectionDot: View {
  @ObservedObject var m: Model
  let shot: Shot
  let w: CGFloat
  let h: CGFloat
  var body: some View {
    // Keep the hit target clear of Dismiss and Copy even for extreme crops.
    let inset = min(max(0, (w - h * m.ratio(shot)) / 2), max(0, w / 2 - 32))
    let top = min(max(0, (h - w / m.ratio(shot)) / 2), max(0, h / 2 - 50))
    let mark = Group {
      if m.selected.contains(shot.id) {
        Image(systemName: "checkmark.circle.fill")
          .font(.system(size: 19, weight: .semibold))
          .foregroundStyle(actionBlue).background(.white, in: .circle)
      } else {
        Circle().fill(.black.opacity(0.24))
          .overlay(Circle().strokeBorder(.white, lineWidth: 1.7))
          .frame(width: 18, height: 18)
      }
    }.shadow(color: .black.opacity(0.22), radius: 1, y: 0.5)
    Group {
      if m.choosing {
        mark.frame(width: 32, height: 32).allowsHitTesting(false)
      } else {
        mark.opacity(m.hot == shot.id ? 1 : 0)
          .frame(width: 32, height: 32).contentShape(Rectangle())
          .overlay {
            Grab(shots: [shot], drop: { m.dropped([shot], $0) }) { m.select(shot) }
              .accessibilityLabel("Select screenshot").help("Select screenshot")
          }
      }
    }.padding(.trailing, inset).padding(.top, top)
      .frame(width: w, height: h, alignment: .topTrailing)
      .transition(.opacity)
  }
}

struct Thumb: View {
  @ObservedObject var m: Model
  let items: [Shot]
  let w: CGFloat
  let h: CGFloat
  var filmstrip = false
  var source: Int = 0
  var sticky: Int? = nil
  var shot: Shot { items[0] }
  var selected: Bool { m.selected.contains(shot.id) }
  var active: Bool { !m.choosing && (m.hot == shot.id || m.confirmed(items)) }
  var body: some View {
    ZStack {
      ShotSurface(
        image: shot.preview, w: w, h: h, radius: shot.phone ? min(10, h * 0.056) : 9, active: active,
        floating: source != 0, selected: m.highlighted(shot))
      let payload = selected ? m.chosen : items
      Grab(shots: payload, drop: { m.dropped(payload, $0) },
        modifiedClick: source == 0 ? { m.select(shot, extending: $0) } : nil
      ) {
        if source == 3 {
          if items.count > 1 { m.toggleSpread() } else { m.host?.toggle(shot) }
        } else if source == 0 {
          m.pick(shot)
        } else {
          m.show(source)
        }
      }.accessibilityLabel(
        source == 3
          ? (items.count > 1 ? "Open latest stack" : "Preview latest screenshot")
          : source == 0
            ? (shot.phone ? "iPhone screenshot" : "Mac screenshot")
            : (source == 1 ? "Browse Mac" : "Browse incoming images"))
      .accessibilityAction(named: "Select") { if source == 0 { m.select(shot) } }
      if active && !filmstrip { Actions(m: m, items: items, width: w, height: h, sticky: sticky) }
      // Only where it shows. An unseen circle on every tile made opening and scrolling slower.
      if source == 0 && (m.choosing || m.hot == shot.id) { SelectionDot(m: m, shot: shot, w: w, h: h) }
    }.frame(width: w, height: h).contentShape(Rectangle())
      .onHover { m.point(shot.id, $0) }
  }
}
private struct SelectionBar: View {
  @ObservedObject var m: Model
  var body: some View {
    let count = m.selected.count
    HStack(spacing: 6) {
      VStack(alignment: .leading, spacing: -3) {
        HStack(spacing: 4) {
          Text(count == 0 ? "Select screenshots" : "\(count) selected")
            .font(.system(size: 13, weight: .semibold))
          if count > 0 {
            Button {
              withAnimation(m.small) { m.clearSelection() }
            } label: {
              Text("Clear").font(.system(size: 13, weight: .medium))
                .foregroundStyle(actionBlue).frame(width: 48, height: 26).contentShape(Rectangle())
            }.buttonStyle(Tactile()).accessibilityLabel("Clear selection").help("Deselect all")
          }
        }
        if m.hidden > 0 {
          Text("\(m.hidden) hidden").font(.system(size: 11))
        } else if count == 1 {
          Text("Shift-click the last shot").font(.system(size: 11)).foregroundStyle(.secondary)
        }
      }
      Spacer(minLength: 0)
      if count > 0 {
        Button {
          m.copy(m.chosen)
        } label: {
          let copied = m.confirmed(m.chosen)
          Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "square.on.square")
            .font(.system(size: 13, weight: .semibold)).frame(width: 91, height: 30)
            .foregroundStyle(.white).background(actionBlue, in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 0.6))
            .shadow(color: .black.opacity(0.12), radius: 1.3, y: 1)
        }.buttonStyle(Tactile()).accessibilityLabel("Copy selected screenshots")
      }
    }.lineLimit(1)
  }
}

struct Gallery: View {
  @ObservedObject var m: Model
  @State private var overSelect = false
  // How far the top edge has faded in, from 0 at rest to 1 once the list has moved a little.
  @State private var topFade: CGFloat = 0
  private var glacier: Bool { m.theme == .glacier }
  func tab(_ title: String, _ source: Int) -> some View {
    Button {
      withAnimation(m.small) {
        m.filter = source
        m.hot = nil
      }
    } label: {
      Text(title).font(.system(size: 12.5, weight: m.filter == source ? .semibold : .medium))
        .padding(.horizontal, 12).frame(height: 27).foregroundStyle(
          glacier ? GlacierGel.ink : .black.opacity(m.filter == source ? 0.88 : 0.72)
        )
        .shadow(color: glacier ? .white.opacity(0.6) : .clear, radius: 0.4, y: 0.6)
        .background {
          if glacier {
            if m.filter == source {
              GlacierGel().compositingGroup().shadow(color: .black.opacity(0.25), radius: 0.75, y: 0.5)
            }
          } else {
            Capsule().fill(.white.opacity(m.filter == source ? 0.70 : 0))
              .overlay(Capsule().strokeBorder(.white.opacity(m.filter == source ? 0.55 : 0), lineWidth: 0.6))
          }
        }
    }.buttonStyle(Tactile())
  }
  func line(_ row: Batch) -> some View {
    HStack(spacing: InboxLayout.macGap) {
      ForEach(row.shots) { s in
        let tile = m.tileSize(s, count: row.shots.count)
        Thumb(m: m, items: [s], w: tile.width, h: tile.height)
      }
    }.frame(maxWidth: .infinity)
  }
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 6) {
        HStack(spacing: 0) {
          tab("All", 0)
          tab("Mac", 1)
          tab("Incoming", 2).help("AirDrops and iPhone screenshots")
        }.padding(2.5)
          .background(glacier ? GlacierGel.ink.opacity(0.105) : .black.opacity(0.033), in: Capsule())
          .overlay {
            if glacier {
              Capsule().strokeBorder(
                LinearGradient(colors: [.black.opacity(0.39), .white.opacity(0.29)],
                  startPoint: .top, endPoint: .bottom), lineWidth: 0.65).allowsHitTesting(false)
            }
          }
        Spacer()
        Button {
          withAnimation(m.small) {
            if m.choosing {
              m.cancelSelection()
            } else {
              m.choosing = true
              m.hot = nil
            }
          }
        } label: {
          Text(m.choosing ? "Done" : "Select").font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(
              m.choosing ? Color(red: 0.01, green: 0.20, blue: 0.53) : (glacier ? GlacierGel.ink : .black.opacity(0.84))
            )
            // As tall as the tabs beside it, and as wide for either word.
            .frame(width: 66, height: 32)
            .background((glacier ? GlacierGel.ink : .black).opacity(overSelect ? 0.14 : 0.07), in: Capsule())
            .contentShape(Capsule())
        }.buttonStyle(Tactile())
          .onHover { inside in withAnimation(.easeOut(duration: 0.12)) { overSelect = inside } }
      }.padding(.leading, 19).padding(.trailing, 13).frame(height: 59)
      let rows = m.lines
      if rows.isEmpty {
        Text("No screenshots yet").font(.system(size: 14)).foregroundStyle(.secondary).frame(
          maxWidth: .infinity, maxHeight: .infinity)
      } else {
        ScrollViewReader { reader in
          ScrollView(.vertical) {
            // Built once when the Inbox opens. Building rows as they scroll in made the list stutter.
            VStack(spacing: PhotoRows.gap) {
              ForEach(rows) { row in
                if row.isBatch {
                  InboxBatch(m: m, batch: row, showDivider: row.id != rows.last?.id) { needsScroll in
                    let opening = m.expandedBatchID != row.id
                    let motion = Animation.timingCurve(0.25, 0.1, 0.22, 1, duration: opening ? 0.29 : 0.23)
                    withAnimation(m.reduced ? nil : motion) {
                      m.toggleBatch(row.id)
                      if opening && needsScroll {
                        reader.scrollTo(row.id, anchor: .top)
                      }
                    }
                  }
                  .padding(.top, row.id == rows.first?.id ? 0 : 6).padding(.bottom, 6)
                } else if row.phone {
                  ForEach(m.photoRows(row.shots)) { PhotoRowView(m: m, row: $0) }
                } else {
                  line(row)
                }
              }
            }.padding(.top, 3).padding(.bottom, 14).padding(.horizontal, 10)
          }
          .onScrollGeometryChange(for: CGFloat.self) { g in
            // Settles at 1, so only the first few points of a scroll update anything.
            min(1, max(0, (g.contentOffset.y + g.contentInsets.top) / 20))
          } action: { _, now in
            topFade = now
          }
          .mask {
            VStack(spacing: 0) {
              LinearGradient(
                stops: [
                  .init(color: .black.opacity(1 - topFade), location: 0),
                  .init(color: .black.opacity(1 - topFade * 0.55), location: 0.45),
                  .init(color: .black, location: 1),
                ], startPoint: .top, endPoint: .bottom
              ).frame(height: 22)
              Color.black
            }
          }
          .onScrollPhaseChange { _, phase in m.scrolling = phase != .idle }
          .onDisappear { m.scrolling = false }
        }.id(m.filter)
      }
      if m.choosing {
        Divider()
        SelectionBar(m: m).padding(.leading, 21).padding(.trailing, 13).frame(height: 43)
      }
    }.frame(width: 360, height: m.panelHeight)
      // The list runs to the edge of the panel and follows its corners.
      .clipShape(.rect(cornerRadius: 26, style: .continuous))
      // Behind the list, never around it: glass that holds the list is worked out again on every frame.
      .background {
        if glacier {
          GlacierPanel()
        } else {
          Color.clear.glassEffect(.regular, in: .rect(cornerRadius: 26))
        }
      }
  }
}
private struct Miniatures: View {
  var hovered: Bool
  @ObservedObject var m: Model
  private struct Mini: Identifiable {
    let id: Int
    let image: NSImage
    let bounds: CGSize
    let angle: Double
    let x: CGFloat
  }
  private var cards: [Mini] {
    let shots = Array(m.all.prefix(3).reversed())
    let images = shots.map { $0.preview }
    let sizes = images.map { im -> CGSize in
      let aspect = im.size.width / im.size.height
      if aspect < 0.82 { return CGSize(width: 16, height: 26) }
      if aspect > 1.18 { return CGSize(width: 28, height: 21) }
      return CGSize(width: 24, height: 24)
    }
    guard let front = sizes.last else { return [] }
    let extra = min(44 - front.width - 2, CGFloat(shots.count - 1) * 12)
    let advance = extra / CGFloat(max(1, shots.count - 1))
    return shots.indices.map { i in
      let progress = Double(i) - Double(shots.count - 1) / 2
      let x = CGFloat(i) * advance + (sizes[i].width - front.width - extra) / 2
      return Mini(
        id: shots[i].id, image: images[i], bounds: sizes[i],
        angle: progress * (shots.count == 2 ? 9 : 6), x: x)
    }
  }
  var body: some View {
    let visible = cards
    ZStack {
      ForEach(visible) { mini in
        let shape = RoundedRectangle(
          cornerRadius: min(5, mini.bounds.width * 0.25), style: .continuous)
        Image(nsImage: mini.image).resizable().interpolation(.high).scaledToFill()
          .frame(width: mini.bounds.width + 2, height: mini.bounds.height + 2)
          .clipShape(shape)
          .overlay(shape.strokeBorder(.white.opacity(hovered ? 0.69 : 0.54), lineWidth: 0.75))
          .compositingGroup()
          .shadow(color: .black.opacity(0.22), radius: 0.8, y: 0.5)
          .rotationEffect(.degrees(mini.angle)).offset(x: mini.x)
          .transition(
            m.reduced
              ? .opacity
              : .asymmetric(
                insertion: .scale(scale: 0.84).combined(with: .offset(x: 6)).combined(
                  with: .opacity), removal: .opacity))
      }

    }.frame(width: 44, height: 30).accessibilityHidden(true)
  }
}
struct Pose {
  var x: CGFloat = 0
  var y: CGFloat = 0
  var angle: Double = 0
  var scale: CGFloat = 1
  init(_ kind: Int, _ index: Int, _ count: Int) {
    guard count > 1 else { return }
    let d = CGFloat(index)
    switch kind {
    case 0:
      scale = 1 - d * 0.052
      y = -d * 8.5
    case 1:
      scale = 1 - d * 0.09
      y = -d * 16
    case 2:
      scale = 1 - d * 0.024
      x = d * 7.5
      y = -d * 8.5
    default:
      scale = 1 - d * 0.065
      x = -d * 10
    }
  }
}
private func segment(_ x: Double, _ a: Double, _ b: Double) -> Double {
  let t = min(1, max(0, (x - a) / (b - a)))
  return t * t * (3 - 2 * t)
}
private struct Deck: View, Animatable {
  @ObservedObject var m: Model
  let batch: Batch
  var travel: Double
  var animatableData: Double {
    get { travel }
    set { travel = newValue }
  }
  var grid: StackGrid { m.grid(batch) }
  var rect: CGRect { grid.card }
  var open: Bool { m.unfolded && batch.id == m.latestID }
  var visible: Bool { m.spreadID == batch.id }
  var multiRow: Bool { grid.rowCount > 1 }
  func face(_ s: Shot, _ n: Int, inGrid: Bool = false) -> some View {
    let layout = grid
    let r = layout.card
    let w = r.width
    let h = r.height
    let depth = visible ? 1.0 : 0.72
    // Keep the original offset stack in place until the unfolding cards cover it.
    let pose = m.stackPose(batch, min(n, 2))
    let destination = layout.offset(n)
    let level = min(4, (layout.count - 1 - n) / layout.maxColumns)
    let lag = CGFloat(level) * 0.09
    let progress = inGrid ? max(0, (travel - lag) / (1 - lag)) : (multiRow ? 0 : travel)
    let p = m.reduced ? (open && (inGrid || !multiRow) ? 1.0 : 0.0) : progress
    let column = min(n, 2)
    let lift = m.reduced ? 0 : CGFloat(2 - column) * 10
    let dx = inGrid ? -destination.width * (1 - p) : destination.width * p
    let dy = inGrid ? -(destination.height + layout.hiddenBelow) * (1 - p) : 0
    let x = pose.x * depth * (1 - p) + dx - (n == 0 ? 17 * p * (1 - p) : 0)
    let y = pose.y * depth * (1 - p) + dy - lift * p * (1 - p)
    let k = 1 + (pose.scale - 1) * depth * (1 - p) + 0.011 * p
    let individual = open && (inGrid || !multiRow)
    let group = individual ? (m.selected.contains(s.id) ? m.chosen : [s]) : batch.shots
    let cover = n == 0
    let check = m.confirmed(group)
    let hover = m.hot == s.id
    let active = (hover || check) && cover && !open && !inGrid
    let reveal = inGrid || cover ? 1 : segment(p, 0.02, 0.35)
    let radius = 10 + p
    let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
    return ZStack {
      if !cover && !inGrid {
        shape.fill(
          LinearGradient(
            colors: [.white.opacity(n == 1 ? 0.71 : 0.55), .white.opacity(n == 1 ? 0.53 : 0.39)],
            startPoint: .topLeading, endPoint: .bottomTrailing)
        )
        .overlay(shape.strokeBorder(.white.opacity(0.4), lineWidth: 1))
        .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
        .glassEffect(.regular, in: shape)
        .opacity(1 - reveal)
      }
      ShotSurface(
        image: s.preview, w: w, h: h, radius: radius, active: active || (open && !m.choosing && (hover || check)),
        floating: true, selected: individual && m.highlighted(s)
      )
      .opacity(reveal)
      Grab(shots: group, showHand: !open, drop: { m.dropped(group, $0) },
        modifiedClick: individual ? { m.select(s, extending: $0) } : nil
      ) {
        if open { m.pick(s) } else { m.toggleSpread() }
      }.accessibilityLabel(open ? "Preview screenshot" : "Expand \(batch.shots.count) screenshots")
        .accessibilityHint(open ? "" : "Drag to copy all screenshots together")
        .accessibilityHidden(!open && !cover)
      if active {
        Actions(m: m, items: batch.shots, width: w, height: h, sticky: batch.id)
      }
      if individual { SelectionDot(m: m, shot: s, w: w, h: h) }
      if open && !m.choosing && (hover || check) {
        ZStack {
          HStack(spacing: 4) {
            Image(systemName: check ? "checkmark" : "square.on.square").font(
              .system(size: 12, weight: .semibold))
            if !check { Text("Copy").font(.system(size: 12, weight: .medium)) }
          }.frame(width: 67, height: 31).background(.white.opacity(0.96), in: .capsule)
            .frame(width: min(w, 80), height: 44)
            .shadow(color: .black.opacity(0.18), radius: 3, y: 1).allowsHitTesting(false)
            .overlay {
              Grab(shots: [s], drop: { m.dropped([s], $0) },
                modifiedClick: { m.select(s, extending: $0) }
              ) { m.copy([s]) }.accessibilityLabel(
                "Copy one")
            }
        }.transition(.opacity)
      }
    }.frame(width: w, height: h).contentShape(Rectangle())
      .onHover { inside in
        guard batch.id == m.latestID, open else { return }

        withAnimation(m.small) { if inside { m.hot = s.id } else if m.hot == s.id { m.hot = nil } }
      }
      .scaleEffect(k * (open && hover && !m.choosing && !m.reduced ? 1.018 : 1))
      .offset(x: x, y: y)
      .opacity(inGrid ? segment(progress, 0.04, 0.38) : 1)
      .zIndex(Double(-n))
  }
  func row(_ index: Int) -> some View {
    HStack(spacing: grid.columnGap) {
      ForEach(grid.indices(in: index), id: \.self) { i in
        face(batch.shots[i], i, inGrid: true)
      }
    }.frame(width: grid.bounds.width, alignment: .trailing)
  }
  @ViewBuilder var expandedRows: some View {
    let layout = grid
    if layout.scrolls {
      // Natural document order keeps scrolling, dragging and accessibility aligned.
      ScrollView(.vertical) {
        LazyVStack(spacing: layout.rowGap) {
          ForEach(0..<layout.rowCount, id: \.self) { i in row(i) }
        }.padding(9)
      }
      .defaultScrollAnchor(.bottom)
      .onScrollGeometryChange(for: CGFloat.self) { geometry in
        geometry.contentOffset.y + geometry.contentInsets.top
      } action: { _, y in
        m.didScroll(y, batch: batch)
      }
      .scrollIndicators(.hidden)
      .frame(width: layout.bounds.width + 18, height: layout.bounds.height + 18)
      .mask {
        VStack(spacing: 0) {
          LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(
            height: 12)
          Color.black
          LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(
            height: 10)
        }
      }
      .padding(-9)
    } else {
      VStack(spacing: layout.rowGap) {
        ForEach(0..<layout.rowCount, id: \.self) { i in row(i) }
      }
    }
  }
  var body: some View {
    let p = travel
    let r = rect
    ZStack(alignment: .bottomTrailing) {
      if multiRow && (open || p > 0) {
        expandedRows
          .allowsHitTesting(open)
          .accessibilityHidden(!open)
          .transition(.identity)
      }
      ZStack {
        if !multiRow || !open || p < 0.55 {
          ZStack {
            ForEach(Array(batch.shots.prefix(3).enumerated()), id: \.element.id) { n, s in
              face(s, n)
            }
          }
          .opacity(multiRow ? 1 - segment(p, 0.10, 0.52) : 1)
          .allowsHitTesting(!multiRow || !open)
          .accessibilityHidden(multiRow && open)
          .transition(.identity)
        }
        let collapse = m.collapseRect(batch)
        Button {
          m.toggleSpread()
        } label: {
          Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.black.opacity(0.83)).frame(width: 24, height: 24)
            .background(.white.opacity(0.94), in: Circle())
            .glassEffect(.regular.interactive(), in: .circle)
            .overlay(Circle().strokeBorder(.white.opacity(0.48), lineWidth: 0.75))
            .shadow(color: .black.opacity(0.17), radius: 3, y: 1.5)
            .frame(width: collapse.width, height: collapse.height).contentShape(Rectangle())
        }.buttonStyle(Tactile()).accessibilityLabel("Collapse screenshots")
          .help("Collapse screenshots")
          .offset(x: collapse.midX - r.midX - (m.reduced ? 0 : 5 * (1 - p)))
          .opacity(segment(p, 0.68, 0.98)).allowsHitTesting(open && p > 0.68)
          .accessibilityHidden(!open).zIndex(3)
        Button {
          m.tuckAway(batch.id)
        } label: {
          Image(systemName: "xmark").font(.system(size: 10.5, weight: .bold)).frame(
            width: 24, height: 24
          )
          .background(Color.white.opacity(0.92), in: Circle())
          .shadow(color: .black.opacity(0.13), radius: 3, y: 1)
        }.buttonStyle(Tactile()).help("Dismiss preview and keep in Inbox").accessibilityLabel(
          "Dismiss preview"
        )
        .offset(x: (grid.closeCenter.x - r.midX) * p, y: (grid.closeCenter.y - r.midY) * p)
        .opacity(segment(p, 0.76, 1)).allowsHitTesting(open).accessibilityHidden(!open).zIndex(4)
      }.frame(width: r.width, height: r.height)
    }.foregroundStyle(Color.black.opacity(0.84))
  }
}
struct ReturnFlight: View {
  let kind: Int
  let event: Model.Exit
  let rect: CGRect
  let images: [NSImage]
  var body: some View {
    TimelineView(.animation(minimumInterval: 1.0 / 120)) { _ in
      let t = min(1, max(0, (CACurrentMediaTime() - event.start) / event.duration))
      let p = t * t * (3 - 2 * t)
      let q = 1 - p
      let w = rect.width * (1 - 0.8 * p)
      let h = rect.height * (1 - 0.8 * p)
      let x = rect.midX * q + (DockLayout.frame.midX - 9) * p
      let y = rect.midY * q + DockLayout.frame.midY * p
      let fan: Double = event.spread ? q * q : 0
      let ratio = images[0].size.width / images[0].size.height
      let iw = min(w, h * ratio)
      let ih = min(h, w / ratio)
      ZStack {
        ForEach(Array(images.indices.reversed()), id: \.self) { i in
          let pose = Pose(kind, i, images.count)
          Group {
            if i == 0 {
              Image(nsImage: images[i]).resizable().scaledToFit()
            } else {
              RoundedRectangle(cornerRadius: min(9, h * 0.17)).fill(.white.opacity(0.7))
            }
          }.frame(width: iw, height: ih)
            .clipShape(.rect(cornerRadius: min(10, h * 0.2)))
            .overlay(
              RoundedRectangle(cornerRadius: min(10, h * 0.2)).strokeBorder(
                .white.opacity(0.4), lineWidth: 1 - 0.15 * p)
            )
            .shadow(color: .black.opacity(0.14 * q), radius: 5 * q, y: 2 * q)
            .scaleEffect(1 + (pose.scale - 1) * fan)
            .rotationEffect(.degrees(pose.angle * fan))
            .offset(x: pose.x * fan, y: pose.y * fan)
        }
      }.opacity(min(1, q * 1.5)).position(x: x, y: y)
    }.allowsHitTesting(false).accessibilityHidden(true)
  }
}
private struct CopiedPill: View {
  let batch: Batch
  let rect: CGRect

  var body: some View {
    let count = batch.shots.count
    let image = batch.shots[0].preview.size
    let fit = min(rect.width / image.width, rect.height / image.height)
    HStack(spacing: 3) {
      Image(systemName: "checkmark").font(.system(size: 9, weight: .bold))
      Text(count == 1 ? "Copied" : "Copied \(count)")
        .font(.system(size: batch.phone ? 10 : 11, weight: .medium))
        .lineLimit(1).minimumScaleFactor(0.75)
    }
    .foregroundStyle(.white)
    .padding(.horizontal, batch.phone ? 5 : 7).frame(height: batch.phone ? 19 : 21)
    .background(.black.opacity(0.66), in: Capsule())
    .overlay(Capsule().strokeBorder(.white.opacity(0.22), lineWidth: 0.5))
    .padding(.horizontal, 5).padding(.bottom, 6)
    .frame(width: max(68, image.width * fit), height: max(30, image.height * fit),
      alignment: batch.phone ? .bottom : .bottomTrailing)
    .allowsHitTesting(false)
  }
}

struct RecentLayer: View {
  @ObservedObject var m: Model
  var body: some View {
    ZStack(alignment: .bottomTrailing) {
      if let e = m.departing {
        ReturnFlight(
          kind: m.fanStyle, event: e, rect: m.stickyRect(e.batch),
          images: e.batch.shots.prefix(3).map { $0.preview }
        )
        .frame(width: 410, height: size.height).id(e.batch.id).transition(.identity)
      }
      if let b = m.floating {
        let r = m.stickyRect(b)
        let arrive = AnyTransition.scale(scale: 0.885, anchor: .bottom).combined(
          with: .offset(x: 0, y: 10)
        ).combined(with: .opacity)
          .animation(
            .spring(duration: 0.305 * timeScale, bounce: 0.08).delay(
              m.departing == nil ? 0 : 0.025 * timeScale))
        Group {
          if b.shots.count > 1 {
            Deck(m: m, batch: b, travel: m.unfolded ? 1 : 0)
          } else {
            Thumb(m: m, items: b.shots, w: r.width, h: r.height, source: 3, sticky: b.id)
          }
        }
        .overlay {
          if !m.unfolded, m.hot != b.shots.first?.id, m.autoCopiedIDs == b.shots.map(\.id) {
            CopiedPill(batch: b, rect: r)
              .transition(m.reduced ? .opacity : .opacity.combined(with: .offset(y: 3)))
          }
        }
        .padding(.trailing, 410 - r.maxX)
        .padding(.bottom, size.height - r.maxY)
        .id(b.id)
        .transition(
          m.reduced
            ? .opacity
            : .asymmetric(insertion: arrive, removal: .opacity.animation(.easeOut(duration: 0.09))))
      }
    }.frame(width: 410, height: m.canvasHeight, alignment: .bottomTrailing)
  }
}
private struct CapsulePress: ButtonStyle {
  let reduceMotion: Bool
  let glacier: Bool
  func makeBody(configuration: Configuration) -> some View {
    let down = configuration.isPressed
    return configuration.label
      .glassEffect(glacier ? .identity : .regular.interactive(), in: .capsule)
      .background {
        if glacier {
          GlacierGel().compositingGroup()
            .shadow(color: .black.opacity(0.27), radius: 1, y: 1)
            .shadow(color: .black.opacity(0.24), radius: 6, y: 3)
        }
      }
      .environment(\.colorScheme, .dark)
      .scaleEffect(down && !reduceMotion ? 0.98 : 1)
      .animation(
        down || reduceMotion ? .easeOut(duration: 0.075) : .spring(duration: 0.18, bounce: 0.035),
        value: down
      )
      .contentShape(Capsule())
  }
}

private struct DockControl: View {
  @State private var hovered = false
  @ObservedObject var m: Model
  private var glacier: Bool { m.theme == .glacier }
  private var labelSwap: AnyTransition {
    .asymmetric(
      insertion: .opacity.animation(.easeOut(duration: 0.09).delay(0.02)),
      removal: .opacity.animation(.easeOut(duration: 0.085)))
  }
  var compact: some View {
    return Button {
      if m.mode == 0 { m.show() } else { m.fold() }
    } label: {
      HStack(spacing: 7) {
        if m.mode == 0 {
          Group {
            if m.groups.isEmpty {
              Image(systemName: "rectangle.stack").font(.system(size: 15, weight: .medium))
            } else {
              Miniatures(hovered: hovered, m: m)
            }
          }.transition(labelSwap)
        } else {
          Text("Collapse").font(.system(size: 12.5, weight: glacier ? .semibold : .medium)).transition(labelSwap)
        }
        Image(systemName: "chevron.up").font(.system(size: 9.5, weight: .semibold))
          .foregroundStyle(glacier ? GlacierGel.ink : .white)
          .shadow(color: glacier ? .white.opacity(0.65) : .black.opacity(0.42), radius: 0.8, y: 0.5)
          .rotationEffect(.degrees(m.mode == 0 ? 0 : 180))
      }.frame(width: m.dockFrame.width, height: m.dockFrame.height)
        .foregroundStyle(glacier ? GlacierGel.ink : .white)
        .shadow(color: glacier ? .white.opacity(0.5) : .black.opacity(0.45), radius: glacier ? 0.5 : 1.6, y: 0.5)
        .background {
          // Light the glass behind the previews without washing out their colors.
          Capsule()
            .fill(LinearGradient(
              colors: [.white.opacity(glacier ? 0.14 : 0.10), .white.opacity(0.05)],
              startPoint: .top, endPoint: .bottom))
            .overlay {
              Capsule().strokeBorder(
                LinearGradient(colors: [.white.opacity(0.23), .clear], startPoint: .top, endPoint: .bottom),
                lineWidth: 0.7)
            }
            .opacity(hovered && m.mode == 0 ? 1 : 0)
            .allowsHitTesting(false)
        }
        .contentShape(Capsule())
    }.buttonStyle(CapsulePress(reduceMotion: m.reduced, glacier: glacier)).accessibilityLabel(
      m.mode == 0 ? "Open Inbox" : "Collapse")
  }
  var body: some View {
    compact
      .onHover { inside in
        withAnimation(m.reduced ? nil : .easeInOut(duration: inside ? 0.135 : 0.185)) {
          hovered = inside
        }
      }
      .padding(.bottom, DockLayout.bottom).zIndex(3)
  }
}
struct Tray: View {
  @ObservedObject var m: Model
  var entrance: AnyTransition {
    m.reduced
      ? .opacity
      : .scale(scale: 0.9, anchor: .bottomTrailing).combined(with: .offset(y: 7)).combined(
        with: .opacity)
  }
  var body: some View {
    ZStack(alignment: .bottomTrailing) {
      RecentLayer(m: m)
      if m.mode == 2 {
        Gallery(m: m).padding(.bottom, DockLayout.panelInset).transition(entrance)
      }
      if let message = m.notice {
        Text(message).font(.system(size: 13, weight: .medium)).padding(12).background(
          .regularMaterial, in: Capsule()
        ).padding(.bottom, m.mode == 2 ? m.panelHeight + 85 : 305).allowsHitTesting(false)
      }
      if let bar = m.stackBar {
        SelectionBar(m: m)
          .padding(.leading, 16).padding(.trailing, 6)
          .frame(width: bar.width, height: bar.height)
          .background(.white.opacity(0.30), in: Capsule())
          .glassEffect(.regular, in: Capsule())
          .padding(.trailing, DockLayout.frame.maxX - bar.maxX)
          .padding(.bottom, DockLayout.bottom)
          .transition(.opacity)
      }
      DockControl(m: m)
    }.padding(.trailing, DockLayout.trailing).frame(
      width: size.width, height: m.canvasHeight, alignment: .bottomTrailing
    )
    .environment(\.colorScheme, .light)
  }
}
