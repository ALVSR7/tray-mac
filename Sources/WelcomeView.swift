import AppKit
import SwiftUI

extension View {
  fileprivate func welcomeGlass(_ radius: CGFloat) -> some View {
    let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
    return background(.white.opacity(0.53), in: shape)
      .glassEffect(.regular, in: shape)
      .shadow(color: .black.opacity(0.16), radius: 12, y: 5)
  }
}

struct WelcomeView: View {
  @ObservedObject var tour: WelcomeTour
  let setup: () -> Void
  let later: () -> Void
  let proceed: () -> Void
  private var phase: WelcomeTour.Phase { tour.phase }
  private var reduced: Bool { tour.samples.reduced }
  var body: some View {
    GeometryReader { frame in
      let w = frame.size.width
      let h = frame.size.height
      ZStack(alignment: .topLeading) {
        if phase >= .flight {
          Color.black.opacity(phase >= .batch && phase < .done ? 0.25 : 0)
          Tray(m: tour.samples)
            .allowsHitTesting(false).accessibilityHidden(true)
            .opacity(phase >= .landed ? 1 : 0)
            .frame(width: w, height: h, alignment: tour.samples.side.corner)
          TourIllustration(tour: tour, width: w, height: h)
        }
        if phase < .landed {
          let flying = phase == .flight && !reduced
          let inset = DockLayout.trailing + DockLayout.height / 2
          let landing = tour.samples.side == .right ? w - inset : inset
          ZStack {
            Color.clear
              .frame(
                width: flying ? DockLayout.height : 360,
                height: flying ? DockLayout.height : tour.cardHeight)
              .welcomeGlass(flying ? 21 : 29)
            if phase < .fading { intro.transition(.opacity.animation(.easeOut(duration: 0.12))) }
            Image(nsImage: NSApplication.shared.applicationIconImage)
              .resizable().frame(width: flying ? 26 : 84, height: flying ? 26 : 84)
              .offset(y: flying ? 0 : 65 - tour.cardHeight / 2)
          }
          .position(
            x: flying ? landing : w / 2,
            y: flying ? h - DockLayout.bottom - DockLayout.height / 2 : h / 2)
          .animation(reduced ? nil : .timingCurve(0.3, 0, 0.2, 1, duration: 0.55), value: flying)
        }
        if tour.playing && phase >= .landed {
          Button(action: later) {
            HStack(spacing: 6) {
              Text("Skip").fontWeight(.medium)
              Image(systemName: "escape").font(.system(size: 10))
            }.padding(.horizontal, 12).frame(height: 29).welcomeGlass(16)
          }.buttonStyle(.plain).keyboardShortcut(.cancelAction)
            .position(x: tour.samples.side == .right ? 54 : w - 54, y: h - 41)
        }
      }.frame(width: w, height: h).environment(\.colorScheme, .light)
    }
  }

  private func folder(_ url: URL, _ label: String, _ icon: String) -> some View {
    let denied = tour.unavailable.contains(url)
    let ready = phase == .ready || (phase == .blocked && !denied)
    return HStack(spacing: 9) {
      Image(
        systemName: denied ? "exclamationmark.circle.fill" : ready ? "checkmark.circle.fill" : icon
      )
      .font(.system(size: 16, weight: .medium)).frame(width: 21)
      .foregroundStyle(denied ? Color.orange : ready ? Color.green : actionBlue)
      Text(tour.folders.label(for: url)).help(url.path).fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
      Spacer()
      Text(denied ? "No access" : label).foregroundStyle(.secondary).font(.system(size: 12.5))
        .fixedSize()
    }.frame(height: 43)
  }
  private var intro: some View {
    let denied = phase == .blocked
    let none = tour.unavailable.isSuperset(of: tour.folders.locations)
    return VStack(spacing: 0) {
      Spacer().frame(height: 115)
      Text("Welcome to Tray").font(.system(size: 24, weight: .bold)).tracking(-0.6)
      Text(
        denied
          ? "Check Files & Folders in System Settings\nunder Privacy & Security, then retry."
          : "Keep screenshots and AirDrops handy.\nFiles stay in their original folders."
      )
      .font(.system(size: 14)).multilineTextAlignment(.center).lineSpacing(2)
      .foregroundStyle(.secondary).padding(.top, 5)
      VStack(spacing: 0) {
        if tour.folders.shared {
          folder(tour.folders.downloads, "Screenshots & AirDrops", "folder")
        } else {
          folder(tour.folders.mac, "Mac screenshots", "macwindow")
          Divider().padding(.leading, 30)
          folder(tour.folders.downloads, "AirDropped images", "arrow.down.circle")
        }
      }.padding(.horizontal, 14).frame(width: 310, height: tour.folders.shared ? 48 : 92)
        .background(.white.opacity(0.48), in: .rect(cornerRadius: 17)).padding(.vertical, 19)
      if phase == .checking || phase == .ready {
        if phase == .ready {
          Label(tour.unavailable.isEmpty ? "Ready" : "Using one folder", systemImage: "checkmark")
            .fontWeight(.semibold)
        } else {
          Text("Allow folder access when macOS asks.").fontWeight(.medium)
        }
      } else {
        Button(action: setup) {
          Text(denied ? "Check folders again" : "Set up folder access")
            .font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
            .frame(width: 310, height: 35).background(actionBlue.gradient, in: Capsule())
        }.buttonStyle(Tactile()).keyboardShortcut(.defaultAction)
        Button(
          denied && !none ? "Continue with available folder" : "Later",
          action: denied && !none ? proceed : later
        )
        .buttonStyle(.plain).foregroundStyle(.secondary).padding(.top, 13)
        .keyboardShortcut(.cancelAction)
      }
      Spacer(minLength: 0)
    }.frame(width: 340, height: tour.cardHeight)
  }
}

private struct TourIllustration: View {
  @ObservedObject var tour: WelcomeTour
  let width: CGFloat
  let height: CGFloat
  private var phase: WelcomeTour.Phase { tour.phase }
  private var model: Model { tour.samples }
  private var onRight: Bool { model.side == .right }
  private func across(_ fromEdge: CGFloat) -> CGFloat { onRight ? width - fromEdge : fromEdge }
  private var dock: CGPoint {
    CGPoint(
      x: across(DockLayout.trailing + DockLayout.width / 2),
      y: height - DockLayout.bottom - DockLayout.height / 2)
  }
  private var grip: CGPoint {
    let h = model.all.first.map { model.tileSize($0, count: 1).height } ?? 150
    return CGPoint(
      x: across(onRight ? DockLayout.trailing + 338 : DockLayout.trailing + 22),
      y: height - DockLayout.panelInset - model.panelHeight + 87 + h)
  }
  private var destination: CGPoint {
    CGPoint(
      x: onRight ? max(112, width - 645) : min(width - 112, 645),
      y: height - DockLayout.panelInset - model.panelHeight / 2)
  }
  private var dragTarget: CGPoint { phase < .drag ? grip : destination }
  var body: some View {
    ZStack(alignment: .topLeading) {
      Color.clear
      if phase >= .batch && phase <= .copied, let group = model.floating {
        let rect = model.stickyRect(group).offsetBy(
          dx: onRight ? width - size.width : 0, dy: height - size.height)
        RoundedRectangle(cornerRadius: 17).stroke(.white.opacity(0.7), lineWidth: 1)
          .frame(width: rect.width + 35, height: rect.height + 25)
          .position(x: rect.midX + 10 * model.side.outward, y: rect.midY - 6)
        HStack(spacing: 14) {
          if !onRight { Image(systemName: "arrow.left").foregroundStyle(actionBlue) }
          VStack(alignment: .leading, spacing: 3) {
            Text("Sample AirDrop").fontWeight(.semibold)
            Text("Copy or drag all three.").font(.system(size: 12)).foregroundStyle(.secondary)
          }
          if onRight { Image(systemName: "arrow.right").foregroundStyle(actionBlue) }
        }.padding(.horizontal, 15).frame(height: 54).welcomeGlass(19)
          .position(x: onRight ? rect.minX - 111 : rect.maxX + 111, y: rect.midY)
        if phase == .copy { pointer(x: rect.midX + 15, y: rect.midY + 6) }
      }
      if phase == .capsule {
        Capsule().stroke(.white.opacity(0.78), lineWidth: 1).frame(width: 98, height: 51).position(
          dock)
        HStack {
          if !onRight { Image(systemName: "arrow.left").foregroundStyle(actionBlue) }
          Text("Recent captures")
          if onRight { Image(systemName: "arrow.right").foregroundStyle(actionBlue) }
        }
        .fontWeight(.medium).padding(.horizontal, 14).frame(height: 38).welcomeGlass(20)
        .position(x: dock.x - 146 * model.side.outward, y: dock.y)
        pointer(x: dock.x + 12, y: dock.y + 7)
      }
      if phase >= .lift && phase <= .drop {
        dropTarget.position(destination)
        if phase != .drop {
          pile.position(dragTarget).animation(dragMotion, value: phase)
        }
      }
      if phase >= .grab && phase <= .drag {
        pointer(x: dragTarget.x, y: dragTarget.y).animation(dragMotion, value: phase)
      }
      if phase == .settings {
        HStack {
          Image(systemName: "arrow.up").foregroundStyle(actionBlue)
          Text("Theme & preview time").fontWeight(.medium)
        }.padding(.horizontal, 14).frame(height: 39).welcomeGlass(20)
          .position(x: min(width - 108, max(108, tour.menuX + 75)), y: 33)
        pointer(x: tour.menuX - 4, y: 6)
      }
      if phase >= .menu && phase <= .timing { menu }
    }.frame(width: width, height: height)
      .allowsHitTesting(false).accessibilityHidden(true)
  }
  private var dragMotion: Animation? {
    model.reduced ? nil : .timingCurve(0.34, 0, 0.17, 1, duration: 0.78)
  }
  private func pointer(x: CGFloat, y: CGFloat) -> some View {
    Image(nsImage: NSCursor.arrow.image).resizable().scaledToFit()
      .frame(width: 25, height: 30).position(x: x + 8, y: y + 10)
      .transition(model.reduced ? .opacity : .offset(x: 35, y: 35).combined(with: .opacity))
  }
  private var images: [Shot] { model.groups.first(where: { $0.phone })?.shots ?? [] }
  private var dropTarget: some View {
    ZStack {
      if phase == .drop {
        HStack(spacing: 7) {
          ForEach(images) { item in
            Image(nsImage: item.preview).resizable().scaledToFit()
              .frame(height: 110).clipShape(.rect(cornerRadius: 6)).shadow(radius: 2)
          }
        }.transition(model.reduced ? .opacity : .scale(scale: 0.85).combined(with: .opacity))
      } else if phase == .lift {
        Text("Drop here").fontWeight(.medium)
      }
    }.frame(width: 206, height: 150).welcomeGlass(25)
      .overlay(
        RoundedRectangle(cornerRadius: 20).strokeBorder(
          .white.opacity(0.8), style: StrokeStyle(lineWidth: 1.2, dash: [5, 4])
        ).padding(6).opacity(phase == .drop ? 0 : 1))
  }
  private var pile: some View {
    ZStack(alignment: .topTrailing) {
      ForEach(Array(images.reversed().enumerated()), id: \.offset) { n, item in
        Image(nsImage: item.preview).resizable().scaledToFit().frame(height: 105)
          .clipShape(.rect(cornerRadius: 7)).shadow(radius: 3)
          .offset(x: CGFloat(2 - n) * 6, y: CGFloat(n - 2) * 4)
      }
      Text("3").fontWeight(.semibold).foregroundStyle(.white).frame(width: 21, height: 21)
        .background(actionBlue, in: Circle()).overlay(Circle().stroke(.white, lineWidth: 1.5))
        .offset(x: 20, y: -15)
    }
  }
  private func row(
    _ title: String, selected: Bool = false, checked: Bool = false, detail: String? = nil
  ) -> some View {
    HStack(spacing: 6) {
      if detail == nil {
        Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold)).opacity(
          checked ? 1 : 0)
      }
      Text(title)
      Spacer(minLength: 2)
      if let detail {
        Text(detail).font(.system(size: 12)).opacity(0.72)
        Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
      }
    }.padding(.horizontal, 9).frame(height: 29)
      .foregroundStyle(selected ? Color.white : .black.opacity(0.88))
      .background(selected ? actionBlue : Color.clear, in: .rect(cornerRadius: 8))
  }
  private var menu: some View {
    let timing = phase == .timing
    let left = tour.menuX > width / 2
    let center =
      left
      ? min(width - 120, max(328, tour.menuX - 64)) : max(120, min(width - 328, tour.menuX + 64))
    return ZStack(alignment: .topLeading) {
      VStack(spacing: 0) {
        row("Theme", selected: !timing, detail: tour.theme.rawValue)
        row(
          "Hide Preview After", selected: timing,
          detail: tour.delay == .never ? "Never" : "\(tour.delay.rawValue)s")
      }.padding(5).frame(width: 218).welcomeGlass(15).position(x: center, y: 40)
      VStack(spacing: 0) {
        if timing {
          ForEach(PreviewDelay.allCases, id: \.rawValue) { option in
            row(option.title, checked: option == tour.delay)
          }
        } else {
          ForEach(TrayTheme.allCases, id: \.rawValue) { option in
            row(
              option.rawValue, selected: phase == .glacier && option == .glacier,
              checked: option == tour.theme)
          }
        }
      }.padding(5).frame(width: 206).welcomeGlass(15)
        .position(x: center + (left ? -212 : 212), y: timing ? 98 : 40)
    }
  }
}
