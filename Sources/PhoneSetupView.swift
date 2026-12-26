import SwiftUI

struct PhoneSetupView: View {
  @ObservedObject var setup: PhoneSetup
  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Image(systemName: "iphone").font(.title2).foregroundStyle(actionBlue)
        Text("iPhone Screenshots").font(.system(size: 21, weight: .semibold)).tracking(-0.5)
        Spacer()
        SymbolButton(icon: "xmark", label: "Close", act: setup.close).keyboardShortcut(
          .cancelAction)
      }
      Spacer()
      Toggle(isOn: Binding(get: { setup.enabled }, set: setup.toggle)) {
        HStack {
          Text("Show in Tray")
          Spacer()
        }
      }
      .toggleStyle(.switch).fontWeight(.semibold)
      Text(
        "Tray reads remote images from Universal Clipboard and keeps screenshots here for 24 hours."
      )
      .font(.system(size: 13)).foregroundStyle(.secondary).fixedSize(
        horizontal: false, vertical: true
      ).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
      Spacer()
      VStack(alignment: .leading, spacing: 12) {
        step(
          1, "Get Tray Clip",
          "Add it to iCloud Drive below. On iPhone, tap Tray Clip in Files → iCloud Drive → Shortcuts."
        )
        step(
          2, "Choose when to copy",
          "Edit Tray Clip → Automation → Screenshot. Select Photos only. Turn off Confirm Before Run."
        )
        step(
          3, "Take a screenshot",
          "Save it to Photos, then paste on Mac with ⌘V. Each screenshot replaces your clipboard.")
      }.padding(14).background(.white.opacity(0.58), in: .rect(cornerRadius: 18))
      Spacer()
      if let issue = setup.issue {
        Text(issue).foregroundStyle(.red).font(.system(size: 13))
      } else if setup.received {
        Label("Screenshot received", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
      } else if let name = setup.shortcutPath {
        Text("Look for \(name) in Files. Sync may take a minute.").font(.system(size: 13))
      } else {
        Text(
          "Use the same Apple Account and iOS 27+. Keep Handoff, Wi-Fi and Bluetooth on."
        ).font(.system(size: 13)).foregroundStyle(.secondary)
      }
      Spacer()
      if setup.shortcutPath != nil {
        Button(action: setup.close) {
          Text("Done").fontWeight(.semibold).frame(maxWidth: .infinity).frame(height: 40)
            .foregroundStyle(.white).background(actionBlue, in: Capsule())
        }.buttonStyle(Tactile())
      } else {
        Button(action: setup.prepare) {
          Text(
            setup.preparing
              ? "Preparing…"
              : (setup.received ? "Get Tray Clip Again" : "Add Shortcut to iCloud Drive")
          )
          .fontWeight(.semibold).frame(maxWidth: .infinity).frame(height: 40)
          .foregroundStyle(.white).background(actionBlue, in: Capsule())
        }.buttonStyle(Tactile()).disabled(setup.preparing)
      }
      Text("Turn off any older Tray automation on iPhone.").font(.system(size: 12)).foregroundStyle(
        .secondary
      ).padding(.top, 7)
    }
    .font(.system(size: 14)).lineSpacing(1.5).tint(actionBlue)
    .padding(24).frame(width: 410, height: 524)
    .background(.white.opacity(0.60), in: .rect(cornerRadius: 30))
    .glassEffect(.regular, in: .rect(cornerRadius: 30))
    .shadow(color: .black.opacity(0.19), radius: 13, y: 7)
    .environment(\.colorScheme, .light).frame(width: 460, height: 560)
  }
  private func step(_ number: Int, _ label: String, _ detail: String) -> some View {
    HStack(alignment: .top, spacing: 10) {
      Text(String(number)).font(.system(size: 12, weight: .semibold)).frame(width: 21, height: 21)
        .background(actionBlue.opacity(0.09), in: Circle()).foregroundStyle(actionBlue)
      VStack(alignment: .leading, spacing: 3) {
        Text(label).fontWeight(.semibold)
        Text(detail).font(.system(size: 13)).foregroundStyle(.secondary).fixedSize(
          horizontal: false, vertical: true)
      }.frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}
