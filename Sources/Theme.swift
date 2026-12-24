import SwiftUI

enum TrayTheme: String, CaseIterable {
  case standard = "Default"
  case glacier = "Glacier"

  static let key = "trayTheme"
  static func read(_ preferences: UserDefaults) -> Self {
    preferences.string(forKey: key).flatMap(Self.init(rawValue:)) ?? .standard
  }
}

private func rgb(_ hex: Int, _ opacity: Double = 1) -> Color {
  Color(
    red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255,
    blue: Double(hex & 255) / 255, opacity: opacity)
}

private func vertical(_ colors: [Color]) -> LinearGradient {
  LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
}

// Shared by the selected filter and both sizes of the floating capsule.
struct GlacierGel: View {
  static let ink = rgb(0x062446)
  var body: some View {
    GeometryReader { proxy in
      let w = proxy.size.width
      let h = proxy.size.height
      let shape = Capsule()
      ZStack(alignment: .top) {
        vertical([0x0042ae, 0x0372fc, 0x0165e3, 0x008ffc, 0x4bdcff, 0xa5efff].map { rgb($0) })
        LinearGradient(
          colors: [rgb(0x001835, 0.15), .clear, .clear, rgb(0x001835, 0.15)],
          startPoint: .leading, endPoint: .trailing)
        Ellipse().fill(.white.opacity(0.4)).frame(width: w * 0.71, height: h * 0.19)
          .blur(radius: h * 0.08).offset(y: h * 0.76)
        Capsule().fill(vertical([.white.opacity(0.84), .white.opacity(0.31)]))
          .frame(width: max(0, w - h * 0.36), height: h * 0.355).padding(.top, h * 0.06)
        shape.strokeBorder(
          vertical([.white.opacity(0.8), .white.opacity(0.12), .white.opacity(0.45)]),
          lineWidth: 0.9)
      }.clipShape(shape)
        .overlay(shape.strokeBorder(rgb(0x002e91, 0.48), lineWidth: 0.55))
    }.allowsHitTesting(false).accessibilityHidden(true)
  }
}

struct GlacierPanel: View {
  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
    ZStack(alignment: .top) {
      vertical([0x7acaff, 0xaadeff, 0x84c7ff, 0xb1e7ff, 0x9ce5ff].map { rgb($0, 0.46) })
      Canvas { context, size in
        var lines = Path()
        for y in stride(from: CGFloat.zero, to: size.height, by: 3) {
          lines.addRect(CGRect(x: 0, y: y, width: size.width, height: 1))
        }
        context.fill(lines, with: .color(rgb(0x13589e, 0.052)))
      }
      LinearGradient(
        colors: [rgb(0x002a79, 0.08), .clear, .clear, .clear, .clear, rgb(0x002a79, 0.08)],
        startPoint: .leading, endPoint: .trailing)
      RadialGradient(
        colors: [rgb(0x9aefff, 0.3), .clear], center: UnitPoint(x: 0.46, y: 1.35),
        startRadius: 155, endRadius: 287)
      vertical([.white.opacity(0.48), .white.opacity(0.14), .clear]).frame(height: 66)
      vertical([.clear, rgb(0x7be5ff, 0.25)]).frame(height: 14)
        .frame(maxHeight: .infinity, alignment: .bottom)
    }.clipShape(shape)
      .glassEffect(.regular, in: shape)
      .shadow(color: rgb(0x000e2c, 0.18), radius: 1, y: 1)
      .shadow(color: rgb(0x000b24, 0.24), radius: 14, y: 7)
      .allowsHitTesting(false).accessibilityHidden(true)
  }
}

let glassInk = Color.black.opacity(0.9)
// See-through like the Dock: what is behind stays visible, and only the edge is lit. For the small
// capsule only: on anything larger, clear glass barely blurs and text behind it runs into the content.
struct LitGlass<S: InsettableShape>: ViewModifier {
  let shape: S
  var hovered = false
  func body(content: Content) -> some View {
    content
      .glassEffect(.clear.tint(.white.opacity(hovered ? 0.24 : 0)).interactive(), in: shape)
      .overlay {
        // Brightest along the top, and again where the light leaves at the bottom.
        shape.strokeBorder(
          LinearGradient(
            stops: [
              .init(color: .white.opacity(0.7), location: 0),
              .init(color: .white.opacity(0.08), location: 0.4),
              .init(color: .white.opacity(0.08), location: 0.62),
              .init(color: .white.opacity(0.55), location: 1),
            ], startPoint: UnitPoint(x: 0.3, y: 0), endPoint: UnitPoint(x: 0.7, y: 1)), lineWidth: 1
        ).allowsHitTesting(false)
      }
      .background {
        // Cut out under the glass, so the shadow never grays what shows through it.
        ZStack {
          shape.fill(.black).shadow(color: .black.opacity(0.12), radius: 4, y: 1.5)
          shape.fill(.black).blendMode(.destinationOut)
        }.compositingGroup().allowsHitTesting(false)
      }
      .environment(\.colorScheme, .light)
  }
}
