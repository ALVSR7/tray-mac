import AppKit
import Foundation

@main struct Watch {
  static func main() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let mac = root.appendingPathComponent("Desktop", isDirectory: true)
    let drop = root.appendingPathComponent("Downloads", isDirectory: true)
    for folder in [mac, drop] {
      try fm.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    defer { try? fm.removeItem(at: root) }
    let data = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: 1206, pixelsHigh: 2622, bitsPerSample: 8,
      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
      bytesPerRow: 0, bitsPerPixel: 0)!.representation(using: .png, properties: [:])!
    try data.write(to: drop.appendingPathComponent("IMG_1111.png"))
    let gate = DispatchSemaphore(value: 0)
    let removed = DispatchSemaphore(value: 0)
    var results = [[Incoming]]()
    var revealed = Set<Original>()
    let watcher = Intake(
      folders: Folders(mac: mac, downloads: drop), unavailable: { _ in fatalError("unavailable") },
      removed: { _ in removed.signal() },
      receivedDrop: { files, _ in revealed.formUnion(files) }
    ) { items, phone in
      print("delivered", items.count, phone, items.map { $0.file.url.lastPathComponent })
      results.append(items)
      gate.signal()
    }
    watcher.start { gate.signal() }
    precondition(gate.wait(timeout: .now() + 3) == .success)
    let file = mac.appendingPathComponent("Screenshot 01.png")
    try data.prefix(8).write(to: file)
    Thread.sleep(forTimeInterval: 0.22)
    precondition(results.isEmpty)
    try data.write(to: file, options: .atomic)
    try data.write(to: mac.appendingPathComponent("unrelated.png"))
    precondition(gate.wait(timeout: .now() + 3) == .success)
    func mark(_ url: URL, _ key: String, _ value: String) {
      precondition(setxattr(url.path, key, value, value.utf8.count, 0, 0) == 0)
    }
    let other = mac.appendingPathComponent("localized.png")
    try data.write(to: other)
    mark(other, "com.apple.metadata:kMDItemIsScreenCapture", "1")
    precondition(gate.wait(timeout: .now() + 3) == .success)
    for i in [3, 2, 1, 4] {
      let url = drop.appendingPathComponent("IMG_300\(i).png")
      try data.write(to: url, options: .atomic)
      if i == 4 { mark(url, "com.apple.quarantine", "0081;123;Safari;id") }
      Thread.sleep(forTimeInterval: 0.07)
    }
    precondition(gate.wait(timeout: .now() + 4) == .success)
    precondition(results.map(\.count) == [1, 1, 3])
    precondition(results.last!.first!.file.url.lastPathComponent == "IMG_3001.png")
    precondition(revealed.isEmpty)
    let pdf = root.appendingPathComponent("Transfer 1.pdf")
    try Data("test".utf8).write(to: pdf)
    mark(pdf, "com.apple.quarantine", "0081;123;AirDrop;id")
    try fm.moveItem(at: pdf, to: drop.appendingPathComponent(pdf.lastPathComponent))
    let late = drop.appendingPathComponent("late.txt")
    try Data("late".utf8).write(to: late)
    Thread.sleep(forTimeInterval: 0.04)
    mark(late, "com.apple.quarantine", "0081;123;sharingd;id")
    let slow = drop.appendingPathComponent("slow.txt")
    try Data("slow".utf8).write(to: slow)
    Thread.sleep(forTimeInterval: 0.5)
    mark(slow, "com.apple.quarantine", "0081;123;sharingd;id")
    Thread.sleep(forTimeInterval: 0.6)
    for i in 1...8 {
      let temp = root.appendingPathComponent("custom\(i).png")
      try data.write(to: temp)
      mark(temp, "com.apple.quarantine", "0081;123;sharingd;id")
      try fm.moveItem(at: temp, to: drop.appendingPathComponent(temp.lastPathComponent))
    }
    precondition(gate.wait(timeout: .now() + 4) == .success)
    precondition(results.map(\.count) == [1, 1, 3, 8])
    precondition(revealed.count == 11 && revealed.allSatisfy(\.current))
    precondition(revealed.contains { $0.url.pathExtension == "pdf" })
    for item in results.last! {
      precondition(revealed.contains(item.file))
      let untouched = try Data(contentsOf: item.file.url)
      precondition(untouched == data)
    }
    print("PASS only tagged AirDrops trigger Finder handling, including PDF, image batch intact")
    try fm.removeItem(at: file)
    precondition(removed.wait(timeout: .now() + 2) == .success)
    precondition(gate.wait(timeout: .now() + 0.6) == .timedOut)
    watcher.stop()
    print(
      "PASS baseline, filtering, partial write, atomic replacement, xattrs, AirDrop grouping, deletion"
    )
  }
}
