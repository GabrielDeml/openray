import Foundation

/// Why the emoji data could not be read. A line is counted from 1, as an editor counts it.
public enum EmojiCatalogError: Error, Equatable, Sendable {
    /// `emoji.tsv` is not in Core's bundle, which is a mistake in the build.
    case fileMissing
    /// The line is neither an `@source` or `@group` line nor an emoji with a name, its
    /// keywords and none or five toned variants.
    case malformed(line: Int)
    case emojiBeforeFirstGroup(line: Int)
    /// The emoji is in the file once already. Usage is counted by the emoji, so two cells
    /// would share one count.
    case duplicateEmoji(line: Int)
}

/// Every emoji the picker offers, in Unicode's groups and order (docs/DESIGN.md §4.12).
///
/// It is read from `emoji.tsv` in Core's resources, which `Scripts/update-emoji-data.sh`
/// makes from Unicode's emoji list and CLDR's English keywords. Every line is separated into
/// columns by tabs:
///
///     @source   where the data comes from; not read
///     @group    Smileys & Emotion
///     😀        grinning face   cheerful|cheery|grin|…
///     👍        thumbs up       +1|good|hand|…   👍🏻 👍🏼 👍🏽 👍🏾 👍🏿
///
/// An emoji line has the emoji, its name, its keywords joined by "|", which may be none, and
/// for an emoji with skin tones its five variants from light to dark, separated by spaces.
public struct EmojiCatalog: Sendable {
    public let groups: [EmojiGroup]
    private let emojiByID: [ItemID: Emoji]
    /// Every emoji in the catalog's order, folded for `search(_:usage:now:)`. It is made here,
    /// off the main actor with the rest of the catalog, so that a keystroke folds nothing.
    let searchEntries: [EmojiSearchEntry]

    init(groups: [EmojiGroup]) {
        self.groups = groups

        var emojiByID: [ItemID: Emoji] = [:]
        var searchEntries: [EmojiSearchEntry] = []
        for group in groups {
            for emoji in group.emoji {
                emojiByID[emoji.id] = emoji
                searchEntries.append(EmojiSearchEntry(emoji: emoji))
            }
        }
        self.emojiByID = emojiByID
        self.searchEntries = searchEntries
    }

    /// Reads the text of `emoji.tsv`.
    ///
    /// - Throws: `EmojiCatalogError`, with the number of the first line that is wrong.
    public init(tsv: String) throws {
        var groups: [EmojiGroup] = []
        var groupName: String?
        var groupEmoji: [Emoji] = []
        var charactersSeen: Set<String> = []

        let lines = tsv.split(separator: "\n", omittingEmptySubsequences: false)
        for (offset, line) in lines.enumerated() {
            let lineNumber = offset + 1
            // The file ends with a line feed, which leaves an empty line after it.
            if line.isEmpty {
                continue
            }
            let columns = line.split(separator: "\t", omittingEmptySubsequences: false)

            // "@" and not "#", because the keycap #️⃣ is an emoji whose line begins with "#".
            if line.hasPrefix("@") {
                switch columns[0] {
                case "@source":
                    // Its text is not read, but its columns are counted: a file with CR LF
                    // line ends is one line, which begins with "@source" and has thousands.
                    if columns.count != 2 {
                        throw EmojiCatalogError.malformed(line: lineNumber)
                    }
                    continue
                case "@group":
                    if columns.count != 2 || columns[1].isEmpty {
                        throw EmojiCatalogError.malformed(line: lineNumber)
                    }
                    if let groupName {
                        groups.append(EmojiGroup(name: groupName, emoji: groupEmoji))
                    }
                    groupName = String(columns[1])
                    groupEmoji = []
                    continue
                default:
                    throw EmojiCatalogError.malformed(line: lineNumber)
                }
            }

            if groupName == nil {
                throw EmojiCatalogError.emojiBeforeFirstGroup(line: lineNumber)
            }
            if columns.count != 3 && columns.count != 4 {
                throw EmojiCatalogError.malformed(line: lineNumber)
            }
            let character = String(columns[0])
            let name = String(columns[1])
            if character.isEmpty || name.isEmpty {
                throw EmojiCatalogError.malformed(line: lineNumber)
            }

            var keywords: [String] = []
            for keyword in columns[2].split(separator: "|") {
                keywords.append(String(keyword))
            }

            var toneVariants: [String] = []
            if columns.count == 4 {
                for variant in columns[3].split(separator: " ") {
                    toneVariants.append(String(variant))
                }
                // The skin tone setting finds its variant by the place in this list.
                if toneVariants.count != 5 {
                    throw EmojiCatalogError.malformed(line: lineNumber)
                }
            }

            if !charactersSeen.insert(character).inserted {
                throw EmojiCatalogError.duplicateEmoji(line: lineNumber)
            }
            groupEmoji.append(
                Emoji(
                    character: character, name: name, keywords: keywords,
                    toneVariants: toneVariants))
        }

        if let groupName {
            groups.append(EmojiGroup(name: groupName, emoji: groupEmoji))
        }
        self.init(groups: groups)
    }

    /// The catalog without what this Mac cannot draw. The data is often a Unicode version
    /// ahead of the system's emoji font, and an emoji the font does not have is drawn as two
    /// or more glyphs, or as a box.
    ///
    /// An emoji that cannot be drawn is left out. One whose variants cannot all be drawn keeps
    /// none of them and is shown without a tone: the skin tone setting holds for all of them
    /// or for none. A group stays, also when none of its emoji are left.
    public func keeping(_ canDraw: (String) -> Bool) -> EmojiCatalog {
        var keptGroups: [EmojiGroup] = []
        for group in groups {
            var keptEmoji: [Emoji] = []
            for emoji in group.emoji {
                if !canDraw(emoji.character) {
                    continue
                }
                if emoji.toneVariants.allSatisfy(canDraw) {
                    keptEmoji.append(emoji)
                } else {
                    let withoutTones = Emoji(
                        character: emoji.character, name: emoji.name, keywords: emoji.keywords)
                    keptEmoji.append(withoutTones)
                }
            }
            keptGroups.append(EmojiGroup(name: group.name, emoji: keptEmoji))
        }
        return EmojiCatalog(groups: keptGroups)
    }

    /// Reads `emoji.tsv` from Core's resources, off the main actor, and keeps what `canDraw`
    /// says the system can draw. A failure is logged here, with the line that is wrong.
    ///
    /// - Parameter canDraw: Whether the system's emoji font draws the sequence as one emoji.
    ///   The app target asks CoreText, which Core may not import.
    @concurrent
    public static func bundled(
        canDraw: @Sendable (String) -> Bool
    ) async throws -> EmojiCatalog {
        do {
            guard let file = Bundle.module.url(forResource: "emoji", withExtension: "tsv") else {
                throw EmojiCatalogError.fileMissing
            }
            let text = try String(contentsOf: file, encoding: .utf8)
            let catalog = try EmojiCatalog(tsv: text)
            return catalog.keeping(canDraw)
        } catch {
            Log.emoji.error("Cannot read the emoji: \(error, privacy: .public)")
            throw error
        }
    }

    /// The emoji with this ID, or nil when the catalog has none such: an ID in the usage from
    /// before a Unicode version that removed the emoji, or of one that this Mac cannot draw.
    public func emoji(withID id: ItemID) -> Emoji? {
        emojiByID[id]
    }
}
