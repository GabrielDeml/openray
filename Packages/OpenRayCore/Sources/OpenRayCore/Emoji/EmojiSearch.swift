import Foundation

/// One emoji as the picker's search compares it: its name and keywords folded by `folded(_:)`,
/// split into words, and kept as UTF-8 bytes (docs/DESIGN.md §4.12), and what it gains for
/// being commonly used.
///
/// Bytes, because the search runs on the main actor at every keystroke. The same comparisons
/// made on `String` took 1.7 to 2.1 ms over every emoji, on bytes about 0.05 ms. The catalog
/// makes one of these for each emoji when it is made, so nothing is folded while the user
/// types.
struct EmojiSearchEntry: Sendable {
    let emoji: Emoji
    /// The whole name, folded: "flag: united states".
    let foldedName: [UInt8]
    let nameWords: [[UInt8]]
    /// The words of every keyword, one after the other. A keyword of two words is found by
    /// either of them.
    let keywordWords: [[UInt8]]
    /// What `CommonEmoji` adds to the emoji's rank, 0 for one that is not on its list.
    let commonUseBonus: Double

    init(emoji: Emoji) {
        self.emoji = emoji

        let foldedName = Self.folded(emoji.name)
        self.foldedName = Array(foldedName.utf8)

        var nameWords: [[UInt8]] = []
        for word in Self.words(of: foldedName) {
            nameWords.append(Array(word.utf8))
        }
        self.nameWords = nameWords

        var keywordWords: [[UInt8]] = []
        for keyword in emoji.keywords {
            let foldedKeyword = Self.folded(keyword)
            for word in Self.words(of: foldedKeyword) {
                keywordWords.append(Array(word.utf8))
            }
        }
        self.keywordWords = keywordWords

        self.commonUseBonus = CommonEmoji.bonusByCharacter[emoji.character] ?? 0
    }

    /// Folds a name, a keyword or the query as the search compares them: as the search
    /// field's text is folded, and without apostrophes. The data writes "o’clock" with
    /// U+2019 and a keyboard types U+0027, so the search keeps neither, and "oclock" finds
    /// the clock faces too.
    static func folded(_ text: String) -> String {
        let normalized = SearchQuery(text).normalized
        return normalized.filter { character in
            character != "'" && character != "\u{2018}" && character != "\u{2019}"
        }
    }

    /// Splits folded text into the words the search compares. Words end at white space and at
    /// ":", "," and "-", so that "flag: United States" has the words "flag", "united" and
    /// "states", and "thumbs-up" finds "thumbs up". A "-" before a digit at the start of a
    /// word is kept: "-1" is a keyword of 👎, and as "1" it would find the keycap 1️⃣ first.
    /// `Scripts/emoji-data.swift` splits the same way when it leaves out keywords that are
    /// words of the name already.
    static func words(of folded: String) -> [Substring] {
        let parts = folded.split { character in
            character.isWhitespace || character == ":" || character == ","
        }

        var words: [Substring] = []
        for part in parts {
            let startsWithMinus = part.first == "-"
            let secondIsDigit = part.dropFirst().first?.isWholeNumber == true
            if startsWithMinus && secondIsDigit {
                words.append(part)
                continue
            }
            for word in part.split(separator: "-") {
                words.append(word)
            }
        }
        return words
    }

    /// How well the emoji has one word of the query, by the best place it is found in: as a
    /// word of the name, a word of a keyword, at the start of either, or inside either. nil
    /// when the emoji does not have the word at all.
    func score(of word: EmojiQueryWord) -> Double? {
        for nameWord in nameWords where nameWord == word.bytes {
            return EmojiSearchScore.nameWord
        }
        for keywordWord in keywordWords where keywordWord == word.bytes {
            return EmojiSearchScore.keywordWord
        }
        for nameWord in nameWords where nameWord.starts(with: word.bytes) {
            return EmojiSearchScore.startOfNameWord
        }
        for keywordWord in keywordWords where keywordWord.starts(with: word.bytes) {
            return EmojiSearchScore.startOfKeywordWord
        }

        // One or two letters are inside so many words that every emoji would be found.
        if !word.mayBeFoundInsideAWord {
            return nil
        }
        for nameWord in nameWords where Self.bytes(of: nameWord, contain: word.bytes) {
            return EmojiSearchScore.insideAWord
        }
        for keywordWord in keywordWords where Self.bytes(of: keywordWord, contain: word.bytes) {
            return EmojiSearchScore.insideAWord
        }
        return nil
    }

    /// Whether `part` is somewhere in `word`. Written out because the standard library's
    /// `contains` for collections made a search of three letters take 20 to 50 ms instead of
    /// a fraction of one. UTF-8 never begins a character with a byte that can continue
    /// another, so a match always starts where a character starts.
    private static func bytes(of word: [UInt8], contain part: [UInt8]) -> Bool {
        if part.count > word.count {
            return false
        }
        let lastStart = word.count - part.count
        for start in 0...lastStart {
            var matched = 0
            while matched < part.count && word[start + matched] == part[matched] {
                matched += 1
            }
            if matched == part.count {
                return true
            }
        }
        return false
    }
}

/// One word of what the user typed, folded.
struct EmojiQueryWord: Sendable {
    let bytes: [UInt8]
    /// Whether the word is long enough, three characters or more, to be found inside another
    /// word: "art" in "heart", but not "he".
    let mayBeFoundInsideAWord: Bool
}

/// What one word of the query scores in an emoji, by where it is found. The quality of an
/// emoji is the mean over the words of the query, and ranking adds what usage and
/// `CommonEmoji` give to it.
enum EmojiSearchScore {
    /// The whole name is the whole query: "fire" for 🔥.
    static let wholeName = 1.0
    static let nameWord = 0.95
    static let keywordWord = 0.9
    static let startOfNameWord = 0.85
    static let startOfKeywordWord = 0.8
    static let insideAWord = 0.5
}

/// The emoji people use most, so that the first cell for "heart" is ❤️ and for "lol" 😂.
///
/// Unicode's data says nothing of how often an emoji is used, and the catalog's order is by
/// shape, so without this the first match is often not the one people use: 😍 for "heart",
/// 😄 for "lol", 😼 for "smile".
/// The user's own picks put that right after a pick or two; this list is for the first
/// impression and for a person who never picks the same emoji twice.
enum CommonEmoji {
    /// The list, most used first. It is kept by hand, in the spirit of the frequency rankings
    /// Unicode has published, and is not read from the bundled data. Each entry is written as
    /// the catalog holds it, fully qualified: ❤️ with U+FE0F, not the bare U+2764. An entry the
    /// catalog does not have, such as one this Mac's font cannot draw, gives no bonus.
    static let mostUsedFirst: [String] = [
        "😂", "❤️", "🤣", "👍", "😭", "🙏", "😘", "🥰", "😍", "😊",
        "🎉", "😁", "💕", "🥺", "😅", "🔥", "☺️", "🤦", "♥️", "🤷",
        "🙄", "😆", "🤗", "😉", "🎂", "🤔", "👏", "🙂", "😳", "🥳",
        "😎", "👌", "💜", "😔", "💪", "✨", "💖", "👀", "😋", "😏",
        "😢", "👉", "💗", "😩", "💯", "🌹", "💞", "🎈", "💙", "😃",
        "😡", "💐", "😜", "🙈", "🤞", "😄", "🤤", "🙌", "🤪", "❣️",
        "😀", "💋", "💀", "👇", "💔", "😌", "💓", "🤩", "🙃", "😬",
        "😱", "😴", "🤭", "😐", "🌞", "😒", "😇", "🌸", "😈", "🎶",
        "✌️", "🎊", "🥵", "😞", "💚", "☀️", "🖤", "💰", "😚", "👑",
        "🎁", "💥", "🙋", "☹️", "😑", "🥴", "👈", "💩", "✅",
    ]

    /// The most the list adds to a rank, which its first entry gets. The others get less in
    /// even steps, down to this divided by the length of the list for the last.
    ///
    /// It is less than either weight of the user's own picks, 0.15 for frecency and 0.25 for
    /// query affinity (`RankingTuning`), so that a pick or two for a query outweighs the list.
    /// It is more than the 0.05 between one place of a word and the next in
    /// `EmojiSearchScore`, so the top of the list can pass an emoji that has the query in a
    /// better place: ❤️, by its keyword "love", goes above 💌 love letter, by its name.
    static let mostUsedBonus = 0.1

    /// What each emoji of the list adds to its rank, under its character. It is worked out
    /// once, when the first catalog is made.
    static let bonusByCharacter: [String: Double] = {
        let count = Double(mostUsedFirst.count)
        var bonuses: [String: Double] = [:]
        for (position, character) in mostUsedFirst.enumerated() {
            let share = (count - Double(position)) / count
            bonuses[character] = mostUsedBonus * share
        }
        return bonuses
    }()
}

extension EmojiCatalog {
    /// The emoji that have every word of the query in their name or keywords, best first
    /// (docs/DESIGN.md §4.12).
    ///
    /// The order is the final rank that every list of OpenRay uses, which is how well the
    /// emoji fits plus what the user's picks add, with what `CommonEmoji` gives an emoji that
    /// people use often added on top. Of two with the same rank, the one Unicode lists first
    /// goes first.
    ///
    /// This is synchronous so that a key pressed right after a letter acts on what that letter
    /// found. It is fast enough for the main actor; `EmojiBenchmarks` measures it.
    ///
    /// - Parameter query: The text of the search field, as typed. One without words, such as
    ///   "" or " - ", finds nothing.
    public func search(_ query: String, usage: UsageSnapshot, now: Date) -> [Emoji] {
        let foldedQuery = EmojiSearchEntry.folded(query)
        let foldedQueryBytes = Array(foldedQuery.utf8)
        // Picks are recorded under the query as the search field folds it, apostrophes and
        // all, so they are looked up under the same text.
        let affinityQuery = SearchQuery(query).normalized

        var queryWords: [EmojiQueryWord] = []
        for word in EmojiSearchEntry.words(of: foldedQuery) {
            let queryWord = EmojiQueryWord(
                bytes: Array(word.utf8), mayBeFoundInsideAWord: word.count >= 3)
            queryWords.append(queryWord)
        }
        if queryWords.isEmpty {
            return []
        }

        var matches: [EmojiSearchMatch] = []
        for (catalogPosition, entry) in searchEntries.enumerated() {
            let quality: Double
            if entry.foldedName == foldedQueryBytes {
                quality = EmojiSearchScore.wholeName
            } else {
                var totalScore = 0.0
                var hasEveryWord = true
                for word in queryWords {
                    guard let score = entry.score(of: word) else {
                        hasEveryWord = false
                        break
                    }
                    totalScore += score
                }
                if !hasEveryWord {
                    continue
                }
                quality = totalScore / Double(queryWords.count)
            }

            let id = entry.emoji.id
            let finalRank = RankedRow.finalRank(
                quality: quality, frecency: usage.frecency(of: id, at: now),
                affinity: usage.affinity(of: id, query: affinityQuery, at: now))
            let rank = finalRank + entry.commonUseBonus
            let match = EmojiSearchMatch(
                emoji: entry.emoji, rank: rank, catalogPosition: catalogPosition)
            matches.append(match)
        }

        matches.sort { first, second in
            if first.rank != second.rank {
                return first.rank > second.rank
            }
            return first.catalogPosition < second.catalogPosition
        }

        var found: [Emoji] = []
        for match in matches {
            found.append(match.emoji)
        }
        return found
    }
}

/// An emoji the search found, with what it is ordered by.
private struct EmojiSearchMatch {
    let emoji: Emoji
    let rank: Double
    /// Where the emoji is in the catalog, which orders it last.
    let catalogPosition: Int
}
