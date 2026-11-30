#!/usr/bin/env swift
// Adds one release to NotchDeck's Sparkle appcast, after checking that its EdDSA signature verifies with
// the public key inside the app, which is exactly what Sparkle checks before it installs an update.
// .github/workflows/release.yml runs it for every release. It also works locally:
//
//   swift Scripts/appcast.swift \
//     --appcast <appcast.xml>       created if missing; a release with the same build number is replaced
//     --app <NotchDeck.app>         version, build number, minimum macOS and SUPublicEDKey come from here
//     --archive <NotchDeck.dmg>     the file that was signed
//     --signature <base64>          printed by: sign_update -p <archive>
//     --url <download URL>          where the archive is published
//     [--notes <file.md>]           release notes, shown in Sparkle's update window
//     [--notes-link <URL>]          "full release notes" link, e.g. the GitHub release page
import CryptoKit
import Foundation

let sparkleNamespace = "http://www.andymatuschak.org/xml-namespaces/sparkle"

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("appcast: \(message)\n".utf8))
    exit(1)
}

// MARK: - Arguments

var options: [String: String] = [:]
var arguments = CommandLine.arguments.dropFirst()
while let flag = arguments.popFirst() {
    guard flag.hasPrefix("--"), let value = arguments.popFirst() else { fail("expected --option value pairs, got \(flag)") }
    options[String(flag.dropFirst(2))] = value
}

func option(_ name: String) -> String {
    guard let value = options[name], !value.isEmpty else { fail("missing --\(name) (see the top of Scripts/appcast.swift)") }
    return value
}

let appcastURL = URL(fileURLWithPath: option("appcast"))
let appURL = URL(fileURLWithPath: option("app"))
let archiveURL = URL(fileURLWithPath: option("archive"))
let signature = option("signature")
let downloadURL = option("url")

// MARK: - What the app says about itself

guard let info = NSDictionary(contentsOf: appURL.appendingPathComponent("Contents/Info.plist")) as? [String: Any] else {
    fail("can't read \(appURL.path)/Contents/Info.plist")
}

func infoValue(_ key: String) -> String {
    guard let value = info[key] as? String, !value.isEmpty else { fail("\(key) is missing from the app's Info.plist") }
    return value
}

let name = infoValue("CFBundleName")
let version = infoValue("CFBundleShortVersionString")
let build = infoValue("CFBundleVersion")
let minimumSystemVersion = infoValue("LSMinimumSystemVersion")
guard Int(build) != nil else { fail("CFBundleVersion \(build) must be a whole number so Sparkle can order releases") }

// MARK: - The signature must verify with the key the app ships

guard let archive = try? Data(contentsOf: archiveURL, options: .mappedIfSafe) else { fail("can't read \(archiveURL.path)") }
guard let keyData = Data(base64Encoded: infoValue("SUPublicEDKey")),
    let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData)
else {
    fail("SUPublicEDKey in the app's Info.plist isn't an EdDSA public key from generate_keys")
}
guard let signatureData = Data(base64Encoded: signature), publicKey.isValidSignature(signatureData, for: archive) else {
    fail(
        "the signature doesn't verify with the app's SUPublicEDKey. The private key used to sign and the public key in"
            + " Resources/Info.plist are from different key pairs, so Sparkle would refuse this update.")
}

// MARK: - The appcast

let document: XMLDocument
if FileManager.default.fileExists(atPath: appcastURL.path) {
    do {
        document = try XMLDocument(contentsOf: appcastURL, options: [.nodePreserveCDATA])
    } catch {
        fail("can't parse \(appcastURL.path): \(error.localizedDescription)")
    }
} else {
    document = try! XMLDocument(
        xmlString: """
            <?xml version="1.0" encoding="utf-8"?>
            <rss version="2.0" xmlns:sparkle="\(sparkleNamespace)">
              <channel><title>\(name)</title><language>en</language></channel>
            </rss>
            """)
}
document.characterEncoding = "utf-8"
guard let channel = try? document.nodes(forXPath: "/rss/channel").first as? XMLElement else {
    fail("\(appcastURL.path) has no <rss><channel>")
}

func buildNumber(of item: XMLElement) -> Int? {
    item.elements(forLocalName: "version", uri: sparkleNamespace).first?.stringValue.flatMap { Int($0) }
}

func element(_ name: String, _ value: String, sparkle: Bool = false) -> XMLElement {
    let element = sparkle ? XMLElement(name: "sparkle:\(name)", uri: sparkleNamespace) : XMLElement(name: name)
    element.stringValue = value
    return element
}

let pubDate: String = {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(identifier: "UTC")
    formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
    return formatter.string(from: Date())
}()

let item = XMLElement(name: "item")
item.addChild(element("title", "\(name) \(version)"))
item.addChild(element("pubDate", pubDate))
item.addChild(element("version", build, sparkle: true))
item.addChild(element("shortVersionString", version, sparkle: true))
item.addChild(element("minimumSystemVersion", minimumSystemVersion, sparkle: true))
if let link = options["notes-link"] {
    item.addChild(element("fullReleaseNotesLink", link, sparkle: true))
}
if let notesPath = options["notes"] {
    guard let notes = try? String(contentsOfFile: notesPath, encoding: .utf8) else { fail("can't read \(notesPath)") }
    let description = XMLElement(name: "description")
    description.addAttribute(XMLNode.attribute(withName: "sparkle:format", uri: sparkleNamespace, stringValue: "markdown") as! XMLNode)
    let text = XMLNode(kind: .text, options: .nodeIsCDATA)
    text.stringValue = notes.trimmingCharacters(in: .whitespacesAndNewlines)
    description.addChild(text)
    item.addChild(description)
}
let enclosure = XMLElement(name: "enclosure")
enclosure.addAttribute(XMLNode.attribute(withName: "url", stringValue: downloadURL) as! XMLNode)
enclosure.addAttribute(XMLNode.attribute(withName: "length", stringValue: String(archive.count)) as! XMLNode)
enclosure.addAttribute(XMLNode.attribute(withName: "type", stringValue: "application/octet-stream") as! XMLNode)
enclosure.addAttribute(XMLNode.attribute(withName: "sparkle:edSignature", uri: sparkleNamespace, stringValue: signature) as! XMLNode)
item.addChild(enclosure)

// Newest first. Re-running a release replaces its entry instead of adding a second one.
let existing = channel.elements(forName: "item")
for old in existing where buildNumber(of: old) == Int(build) {
    old.detach()
}
let items = channel.elements(forName: "item")
if let next = items.first(where: { (buildNumber(of: $0) ?? 0) < Int(build)! }) {
    channel.insertChild(item, at: next.index)
} else {
    channel.addChild(item)
}

do {
    try document.xmlData(options: [.nodePrettyPrint, .nodeCompactEmptyElement]).write(to: appcastURL, options: .atomic)
} catch {
    fail("can't write \(appcastURL.path): \(error.localizedDescription)")
}
print("appcast: \(name) \(version) (\(build)) → \(appcastURL.path), \(channel.elements(forName: "item").count) release(s)")
