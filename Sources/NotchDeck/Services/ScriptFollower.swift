import AppKit

/// Finds where you are in a script from the last few words you said.
struct ScriptFollower: Equatable {
    struct Word: Equatable {
        var text: String
        /// Where the word starts in the script, in UTF-16 units.
        var location: Int
    }

    let words: [Word]
    /// The word to be read next.
    private(set) var position = 0

    /// How far ahead to look. Skipping a sentence is fine; jumping to a similar line much later isn't.
    static let lookAhead = 30
    private static let lookBack = 4
    private static let heardWords = 5

    init(script: String) {
        var words: [Word] = []
        script.enumerateSubstrings(in: script.startIndex..., options: .byWords) { word, range, _, _ in
            guard let word else { return }
            words.append(Word(text: Self.normalize(word), location: range.lowerBound.utf16Offset(in: script)))
        }
        self.words = words
    }

    static func normalize(_ word: String) -> String {
        word.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .filter { $0.isLetter || $0.isNumber }
    }

    static func split(_ text: String) -> [String] {
        var words: [String] = []
        text.enumerateSubstrings(in: text.startIndex..., options: .byWords) { word, _, _, _ in
            if let word { words.append(normalize(word)) }
        }
        return words.filter { !$0.isEmpty }
    }

    /// Moves to just after the best match for what was heard. Returns whether the place changed.
    mutating func hear(_ transcript: String) -> Bool {
        let heard = Array(Self.split(transcript).suffix(Self.heardWords))
        guard let last = heard.last, !words.isEmpty else { return false }
        let range = max(0, position - Self.lookBack)..<min(words.count, position + Self.lookAhead)
        var best: (score: Double, end: Int)?
        for end in range where Self.matches(words[end].text, last) {
            // Compare backwards from this word. Speech recognition drops and swaps the odd word.
            var score = 1.0
            for step in 1..<max(heard.count, 1) where end - step >= 0 {
                if Self.matches(words[end - step].text, heard[heard.count - 1 - step]) { score += 1 }
            }
            // Nearer is likelier.
            score -= Double(abs(end + 1 - position)) * 0.04
            if best.map({ score > $0.score }) ?? true { best = (score, end) }
        }
        // One word is enough only right where you are. Further away it takes at least two or three.
        guard let best else { return false }
        let distance = abs(best.end + 1 - position)
        guard best.score >= (distance <= 2 ? 0.8 : distance <= 8 ? 1.6 : 2.0), best.end + 1 != position else { return false }
        position = best.end + 1
        return true
    }

    /// Equal, or for longer words nearly: "colour" and "color", "building" and "buildings".
    private static func matches(_ script: String, _ heard: String) -> Bool {
        if script == heard { return true }
        guard script.count > 4, heard.count > 4, abs(script.count - heard.count) <= 2 else { return false }
        return script.commonPrefix(with: heard).count >= max(script.count, heard.count) - 2
    }

    mutating func restart() { position = 0 }

    /// Where the next word starts in the script, or nil at the end.
    var location: Int? { words.indices.contains(position) ? words[position].location : nil }
    var isFinished: Bool { !words.isEmpty && position >= words.count }
}

/// How far down the script a place is, from 0 to 1. A share rather than points, because SwiftUI rounds line heights.
enum ScriptLayout {
    static func share(at location: Int, in script: String, width: CGFloat, font: NSFont, lineSpacing: CGFloat) -> CGFloat {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineSpacing = lineSpacing
        let storage = NSTextStorage(string: script, attributes: [.font: font, .paragraphStyle: style])
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        layout.ensureLayout(for: container)
        guard location < storage.length else { return 1 }
        let height = layout.usedRect(for: container).maxY
        guard height > 0 else { return 0 }
        return layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: location), effectiveRange: nil).minY / height
    }
}
