import Foundation
import Sparkle

// Use a synthetic host so Sparkle cannot read the installed app's preferences.
// Exit before the main queue runs Sparkle's scheduled update cycle.
@MainActor
func checkStartup() throws -> Bool {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let bundleURL = directory.appendingPathComponent("UpdaterTest.bundle")
    let contents = bundleURL.appendingPathComponent("Contents")
    try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    let source = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
    guard var info = try PropertyListSerialization.propertyList(from: source, format: nil) as? [String: Any] else {
        throw CocoaError(.fileReadCorruptFile)
    }
    info["CFBundleIdentifier"] = "org.example.SparkleProbe.\(UUID().uuidString)"
    info["SUFeedURL"] = "https://example.invalid/appcast.xml"
    info["SUEnableAutomaticChecks"] = false
    let plist = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
    try plist.write(to: contents.appendingPathComponent("Info.plist"))

    guard let host = Bundle(url: bundleURL) else { throw CocoaError(.fileReadCorruptFile) }
    let driver = SPUStandardUserDriver(hostBundle: host, delegate: nil)
    let updater = SPUUpdater(hostBundle: host, applicationBundle: host, userDriver: driver, delegate: nil)
    try updater.start()
    return updater.canCheckForUpdates
}

do {
    guard try checkStartup() else {
        print("Sparkle started but cannot check for updates.")
        exit(1)
    }
} catch {
    print("Sparkle startup verification failed: \(error.localizedDescription)")
    exit(1)
}
