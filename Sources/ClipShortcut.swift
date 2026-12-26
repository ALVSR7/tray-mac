import Foundation

enum ClipShortcut {
  // No pairing material, address, scripts, file operations or image conversion.
  static func workflow() throws -> Data {
    let params: [String: Any] = [
      "UUID": UUID().uuidString, "WFLocalOnly": false,
      "WFInput": [
        "WFSerializationType": "WFTextTokenAttachment", "Value": ["Type": "ExtensionInput"],
      ] as [String: Any],
    ]
    let recipe: [String: Any] = [
      "WFWorkflowName": "Tray Clip", "WFWorkflowTypes": ["ActionExtension"],
      "WFWorkflowInputContentItemClasses": ["WFImageContentItem"],
      "WFWorkflowIcon": [
        "WFWorkflowIconStartColor": 463_140_863, "WFWorkflowIconGlyphNumber": 59771,
      ],
      "WFWorkflowClientVersion": "2700", "WFWorkflowMinimumClientVersion": 900,
      "WFWorkflowMinimumClientVersionString": "900", "WFWorkflowImportQuestions": [],
      "WFWorkflowActions": [
        [
          "WFWorkflowActionIdentifier": "is.workflow.actions.setclipboard",
          "WFWorkflowActionParameters": params,
        ] as [String: Any]
      ],
    ]
    return try PropertyListSerialization.data(fromPropertyList: recipe, format: .binary, options: 0)
  }
  static func export() throws -> String {
    let fm = FileManager.default
    let cloud = fm.homeDirectoryForCurrentUser.appendingPathComponent(
      "Library/Mobile Documents/iCloud~is~workflow~my~workflows/Documents", isDirectory: true)
    guard fm.isWritableFile(atPath: cloud.path) else { throw CocoaError(.fileWriteNoPermission) }
    return try signAndSave(in: cloud)
  }
  static func signAndSave(in cloud: URL) throws -> String {
    let fm = FileManager.default
    let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(
      at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer { try? fm.removeItem(at: dir) }
    let input = dir.appendingPathComponent("unsigned.shortcut")
    let output = dir.appendingPathComponent("Tray Clip.shortcut")
    try workflow().write(to: input, options: .withoutOverwriting)
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
    task.arguments = ["sign", "--mode", "anyone", "--input", input.path, "--output", output.path]
    task.standardInput = FileHandle.nullDevice
    task.standardOutput = FileHandle.nullDevice
    task.standardError = FileHandle.nullDevice
    try task.run()
    let start = ProcessInfo.processInfo.systemUptime
    while task.isRunning {
      if Task.isCancelled || ProcessInfo.processInfo.systemUptime - start > 35 {
        task.terminate()
        throw CocoaError(.userCancelled)
      }
      Thread.sleep(forTimeInterval: 0.1)
    }
    guard task.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
    let data = try Data(contentsOf: output)
    guard data.count > 512, !data.starts(with: Data("bplist".utf8)) else {
      throw CocoaError(.fileWriteUnknown)
    }
    return try save(data, in: cloud)
  }
  static func save(_ data: Data, in cloud: URL) throws -> String {
    // A previously exported file may have been modified by someone else. Never replace it.
    let regular = "Tray Clip.shortcut"
    let name =
      FileManager.default.fileExists(atPath: cloud.appendingPathComponent(regular).path)
      ? "Tray Clip \(UUID().uuidString.prefix(4)).shortcut" : regular
    let url = cloud.appendingPathComponent(name)
    try data.write(to: url, options: .withoutOverwriting)
    return name
  }
}
