import Foundation

/// One cell of the emoji picker (docs/DESIGN.md §4.12): an emoji as Unicode lists it, with the
/// name and the keywords it is found by, and its five skin tones if it has them.
///
/// The variants are not cells of their own. The picker shows every emoji in the one tone that
/// the user chose, so that 👍 is there once and not six times.
public struct Emoji: Sendable, Hashable {
    /// The emoji without a skin tone, fully qualified: "👍", "❤️" with its U+FE0F.
    public let character: String
    /// Unicode's short name, as it is shown: "thumbs up", "flag: United States".
    public let name: String
    /// CLDR's English keywords, without those that are already words of the name.
    public let keywords: [String]
    /// Empty, or the five toned variants from light to dark. An emoji of several people has
    /// the variants in which all of them have the same tone.
    public let toneVariants: [String]

    public init(character: String, name: String, keywords: [String], toneVariants: [String] = []) {
        self.character = character
        self.name = name
        self.keywords = keywords
        self.toneVariants = toneVariants
    }

    /// Usage is counted under the emoji without a tone, so a change of the skin tone setting
    /// keeps what the user picked most.
    public var id: ItemID { .emoji(character) }

    /// What is pasted for the user's skin tone. An emoji without tones, a family for one, is
    /// the same in every tone.
    public func character(in tone: EmojiSkinTone) -> String {
        if toneVariants.isEmpty {
            return character
        }
        switch tone {
        case .standard: return character
        case .light: return toneVariants[0]
        case .mediumLight: return toneVariants[1]
        case .medium: return toneVariants[2]
        case .mediumDark: return toneVariants[3]
        case .dark: return toneVariants[4]
        }
    }

    /// The code points of an emoji as Unicode writes them: "U+1F44D U+1F3FD" for 👍🏽, and at
    /// least four digits, "U+0023 U+FE0F U+20E3" for #️⃣.
    public static func codePoints(of character: String) -> String {
        var codePoints: [String] = []
        for scalar in character.unicodeScalars {
            var digits = String(scalar.value, radix: 16, uppercase: true)
            while digits.count < 4 {
                digits = "0" + digits
            }
            codePoints.append("U+" + digits)
        }
        return codePoints.joined(separator: " ")
    }
}

/// One of Unicode's groups of emoji, such as "Smileys & Emotion", with its emoji in Unicode's
/// order.
public struct EmojiGroup: Sendable, Hashable {
    public let name: String
    public let emoji: [Emoji]

    public init(name: String, emoji: [Emoji]) {
        self.name = name
        self.emoji = emoji
    }
}

/// The skin tone the picker shows and pastes. The raw values are stored as the preference
/// `emoji.skinTone`, so they never change.
public enum EmojiSkinTone: String, Sendable, Codable, CaseIterable {
    /// The yellow of an emoji without a tone. It is not called `none`, which `Optional` has
    /// already: `tone == .none` would compare with nil.
    case standard
    case light
    case mediumLight
    case medium
    case mediumDark
    case dark
}
