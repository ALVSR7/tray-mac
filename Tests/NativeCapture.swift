import AppKit
import ScreenCaptureKit

@main struct Capture {
  @MainActor static func main() {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    Task { @MainActor in
      let fm = FileManager.default
      let tmp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
      try! fm.createDirectory(at: tmp, withIntermediateDirectories: true)
      let desktop = tmp.appendingPathComponent("Desktop", isDirectory: true)
      try! fm.createDirectory(at: desktop, withIntermediateDirectories: true)
      let test = desktop.appendingPathComponent("Screenshot test.png")
      let listener = Intake(
        folders: Folders(mac: desktop, downloads: tmp), unavailable: { _ in fatalError() },
        removed: { _ in }
      ) { items, phone in
        guard !phone, let item = items.first, let data = try? Data(contentsOf: item.file.url),
          let src = CGImageSourceCreateWithData(data as CFData, nil),
          let cg = CGImageSourceCreateImageAtIndex(src, 0, nil)
        else { exit(1) }
        let payload = Transfer.prepare([item.file])!
        precondition(payload[0].bytes == data)
        print(
          "PASS macOS window capture via directory watcher", cg.width, cg.height, data.count,
          "bytes preserved")
        try? fm.removeItem(at: tmp)
        exit(0)
      }
      listener.start()
      let w = NSWindow(
        contentRect: NSRect(x: 36, y: 120, width: 320, height: 210), styleMask: .borderless,
        backing: .buffered, defer: false)
      w.backgroundColor = NSColor.systemIndigo
      w.contentView = NSImageView(
        image: NSImage(systemSymbolName: "rectangle.stack.fill", accessibilityDescription: nil)!)
      w.orderFrontRegardless()
      try? await Task.sleep(for: .milliseconds(350))
      guard w.windowNumber > 0 else { exit(1) }
      if CommandLine.arguments.contains("--system") {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-x", "-o", "-l\(w.windowNumber)", test.path]
        try! p.run()
        p.waitUntilExit()
        w.orderOut(nil)
        if p.terminationStatus == 0 { try? await Task.sleep(for: .seconds(3)) }
      } else {
        do {
          let content = try await SCShareableContent.currentProcess
          guard
            let own = content.windows.first(where: { $0.windowID == CGWindowID(w.windowNumber) })
          else { throw CocoaError(.fileNoSuchFile) }
          let filter = SCContentFilter(desktopIndependentWindow: own)
          let config = SCStreamConfiguration()
          config.width = Int(w.frame.width * w.backingScaleFactor)
          config.height = Int(w.frame.height * w.backingScaleFactor)
          config.showsCursor = false
          let cg = try await SCScreenshotManager.captureImage(
            contentFilter: filter, configuration: config)
          let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])!
          try png.write(to: test, options: .atomic)
          w.orderOut(nil)
          try await Task.sleep(for: .seconds(3))
        } catch { print("Window capture failed", error.localizedDescription) }
      }
      listener.stop()
      try? fm.removeItem(at: tmp)
      print("No capture received")
      exit(2)
    }
    app.run()
  }
}
