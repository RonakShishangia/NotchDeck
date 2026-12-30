// Reads the text lists the compiler writes, and compares them with Resources/<language>.lproj. Used by list-strings.sh.
import Foundation

struct Entry: Decodable { let key: String }
struct File: Decodable { let tables: [String: [Entry]] }

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
var keys: Set<String> = []
for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) where file.pathExtension == "stringsdata" {
    let parsed = try JSONDecoder().decode(File.self, from: Data(contentsOf: file))
    keys.formUnion(parsed.tables["Localizable", default: []].map(\.key))
}
// Leave out what has no words once the placeholders are gone.
keys = keys.filter { key in
    let words = key.replacingOccurrences(of: "%([0-9]+\\$)?(@|lld|lf|%)", with: "", options: .regularExpression)
    return words.range(of: "\\p{L}", options: .regularExpression) != nil && !untranslated.contains(key)
}
/// Names that stay the same everywhere.
var untranslated: Set<String> { ["AAPL, MSFT", "AirDrop", "Bluetooth", "Claude", "Claude Code", "Esc", "NotchDeck", "https://", "⌃⌥N"] }

guard CommandLine.arguments.count > 2, CommandLine.arguments[2] == "--check" else {
    for key in keys.sorted() { print(String(decoding: try JSONEncoder().encode(key), as: UTF8.self)) }
    exit(0)
}

var isComplete = true
let resources = URL(fileURLWithPath: "Resources")
let languages = try FileManager.default.contentsOfDirectory(at: resources, includingPropertiesForKeys: nil).filter { $0.pathExtension == "lproj" }
for language in languages.sorted(by: { $0.path < $1.path }) {
    let name = language.deletingPathExtension().lastPathComponent
    // English is written in the code.
    guard name != "en" else { continue }
    let data = try Data(contentsOf: language.appendingPathComponent("Localizable.strings"))
    let table = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String] ?? [:]
    for key in keys.subtracting(table.keys).sorted() { print("\(name): missing \"\(key)\""); isComplete = false }
    for key in Set(table.keys).subtracting(keys).sorted() { print("\(name): no longer used \"\(key)\""); isComplete = false }
}
guard isComplete else { exit(1) }
print("✓ \(keys.count) texts in \(languages.count) languages")
