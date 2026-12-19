import CryptoKit
import Foundation

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

let arguments = CommandLine.arguments
guard arguments.count == 5,
      let info = NSDictionary(contentsOfFile: arguments[1]),
      info["SURequireSignedFeed"] as? Bool == true,
      info["SUAllowsPackageUpdates"] as? Bool == false,
      let keyString = info["SUPublicEDKey"] as? String,
      let keyData = Data(base64Encoded: keyString),
      let tag = info["SPMReleaseTag"] as? String,
      let build = info["CFBundleVersion"] as? String,
      let version = info["CFBundleShortVersionString"] as? String else {
    fail("Missing or invalid Sparkle distribution settings.")
}

guard info["SUVerifyUpdateBeforeExtraction"] as? Bool == true else {
    fail("Sparkle cannot start with SURequireSignedFeed enabled unless SUVerifyUpdateBeforeExtraction is also enabled.")
}

let key = try Curve25519.Signing.PublicKey(rawRepresentation: keyData)
let feed = try Data(contentsOf: URL(fileURLWithPath: arguments[2]))
// Sparkle's signAppcast appends a signature comment after the exact signed bytes.
guard let marker = feed.range(of: Data("<!-- sparkle-signatures:\n".utf8), options: .backwards),
      let trailer = String(data: feed[marker.upperBound...], encoding: .utf8) else {
    fail("Missing Sparkle feed signature.")
}
let content = feed[..<marker.lowerBound]
let lines = trailer.components(separatedBy: "\n")
let prefix = "edSignature: "
guard lines.count == 4, lines[0].hasPrefix(prefix),
      lines[1] == "length: \(content.count)", lines[2] == "-->", lines[3].isEmpty,
      let signature = Data(base64Encoded: String(lines[0].dropFirst(prefix.count))),
      key.isValidSignature(signature, for: content) else {
    fail("Invalid Sparkle feed signature or length.")
}

let document = try XMLDocument(data: content)
let namespace = "http://www.andymatuschak.org/xml-namespaces/sparkle"
let items = try document.nodes(forXPath: "/rss/channel/item")
guard items.count == 1, let item = items.first as? XMLElement,
      item.elements(forLocalName: "version", uri: namespace).first?.stringValue == build,
      item.elements(forLocalName: "shortVersionString", uri: namespace).first?.stringValue == version,
      item.elements(forName: "enclosure").count == 1,
      let enclosure = item.elements(forName: "enclosure").first,
      enclosure.attribute(forName: "url")?.stringValue == arguments[4] + "SimplePodcastManager-\(tag).dmg",
      let encoded = enclosure.attribute(forLocalName: "edSignature", uri: namespace)?.stringValue,
      let archiveSignature = Data(base64Encoded: encoded) else {
    fail("Expected exactly one signed update matching the release.")
}

let archive = try Data(contentsOf: URL(fileURLWithPath: arguments[3]), options: .mappedIfSafe)
guard enclosure.attribute(forName: "length")?.stringValue == String(archive.count),
      key.isValidSignature(archiveSignature, for: archive) else {
    fail("Invalid update DMG signature or length.")
}
