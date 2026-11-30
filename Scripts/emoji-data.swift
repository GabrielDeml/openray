// Makes the emoji picker's data, Packages/OpenRayCore/Sources/OpenRayCore/Resources/emoji.tsv,
// from Unicode's emoji-test.txt and CLDR's English annotations (docs/DESIGN.md §4.12).
// Scripts/update-emoji-data.sh downloads the pinned files and runs it. It reads only the files
// it is given and prints the result, so Scripts/test-release-scripts.sh can run it too.
//
//   swift Scripts/emoji-data.swift <emoji-test.txt> <annotations.json> \
//       <annotationsDerived.json> <CLDR version>
//
//   <emoji-test.txt>           Unicode's list of emoji, with their groups, names and tones
//   <annotations.json>         CLDR's English keywords of single emoji
//   <annotationsDerived.json>  CLDR's English keywords of sequences: flags, families, hair
//   <CLDR version>             for the first line of the file, such as 49.0.0
//
// What it prints, one line each, separated by tabs:
//
//   @source  where the data comes from
//   @group   the name of a group; the emoji below it belong to it
//   👍       thumbs up    +1|good|hand|like|thumb|yes    👍🏻 👍🏼 👍🏽 👍🏾 👍🏿
//
// An emoji line has the emoji, its name, its keywords joined by "|" (there may be none) and,
// for an emoji with skin tones, its five toned variants from light to dark, separated by
// spaces. The marker is "@" and not "#" because the keycap #️⃣ begins with a number sign.
//
// It fails, and says which line of which file is the reason, whenever the data does not fit
// these rules. A new Unicode version that breaks one should stop the update, not ship.

import Foundation

/// Stops the script with the reason on standard error.
func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("emoji-data.swift: \(message)\n".utf8))
    exit(1)
}

let arguments = CommandLine.arguments
if arguments.count != 5 {
    fail(
        "usage: swift emoji-data.swift <emoji-test.txt> <annotations.json> "
            + "<annotationsDerived.json> <CLDR version>")
}
let emojiTestPath = arguments[1]
let annotationsPath = arguments[2]
let derivedAnnotationsPath = arguments[3]
let cldrVersion = arguments[4]

// MARK: Keywords

/// The part of a CLDR annotations file that is read. Both files have the same shape, but the
/// derived one keeps its entries under "annotationsDerived".
struct AnnotationFile: Decodable {
    struct Entries: Decodable {
        /// By the emoji without its U+FE0F variation selectors, which CLDR leaves out.
        let annotations: [String: Annotation]
    }

    struct Annotation: Decodable {
        /// The keywords. A few symbols that are not emoji have none.
        let `default`: [String]?
    }

    let annotations: Entries?
    let annotationsDerived: Entries?
}

func readKeywords(fromFileAt path: String) -> [String: [String]] {
    let data: Data
    do {
        data = try Data(contentsOf: URL(fileURLWithPath: path))
    } catch {
        fail("\(path) could not be read: \(error.localizedDescription)")
    }

    let file: AnnotationFile
    do {
        file = try JSONDecoder().decode(AnnotationFile.self, from: data)
    } catch {
        fail("\(path) is not a CLDR annotations file: \(error)")
    }
    guard let entries = file.annotations ?? file.annotationsDerived else {
        fail("\(path) has neither \"annotations\" nor \"annotationsDerived\".")
    }

    var keywordsByEmoji: [String: [String]] = [:]
    for (emoji, annotation) in entries.annotations {
        if let keywords = annotation.default {
            keywordsByEmoji[emoji] = keywords
        }
    }
    return keywordsByEmoji
}

// The two files have no emoji in common.
var keywordsByEmoji = readKeywords(fromFileAt: annotationsPath)
for (emoji, keywords) in readKeywords(fromFileAt: derivedAnnotationsPath) {
    keywordsByEmoji[emoji] = keywords
}

/// The words of a name or keyword, in lower case and without apostrophes. They are split where
/// the picker's search splits them (`EmojiSearchEntry.words(of:)`), so a keyword dropped here
/// is one the search would have found in the name.
func words(of text: String) -> [String] {
    let folded = text.lowercased().filter { character in
        character != "'" && character != "\u{2018}" && character != "\u{2019}"
    }
    let parts = folded.split { character in
        character.isWhitespace || character == ":" || character == ","
    }

    var words: [String] = []
    for part in parts {
        // "-1", a keyword of 👎, stays one word, as it does in the search.
        let startsWithMinus = part.first == "-"
        let secondIsDigit = part.dropFirst().first?.isWholeNumber == true
        if startsWithMinus && secondIsDigit {
            words.append(String(part))
            continue
        }
        for word in part.split(separator: "-") {
            words.append(String(word))
        }
    }
    return words
}

/// The lowercase country code that a flag of two regional indicators spells, such as "us" for
/// 🇺🇸. nil for every other emoji, the flags of England, Scotland and Wales included.
func countryCode(of emoji: String) -> String? {
    let regionalIndicatorA: UInt32 = 0x1F1E6
    let regionalIndicatorZ: UInt32 = 0x1F1FF
    let scalars = Array(emoji.unicodeScalars)
    if scalars.count != 2 {
        return nil
    }

    var code = ""
    for scalar in scalars {
        if scalar.value < regionalIndicatorA || scalar.value > regionalIndicatorZ {
            return nil
        }
        let letter = Unicode.Scalar(scalar.value - regionalIndicatorA + 0x61)!
        code.unicodeScalars.append(letter)
    }
    return code
}

/// The names people use for a country more often than its code.
let countryCodeAliases = ["us": "usa", "gb": "uk", "ae": "uae"]

// MARK: Emoji

/// How emoji-test.txt names the tones, light to dark.
let toneNames = [
    "light skin tone", "medium-light skin tone", "medium skin tone", "medium-dark skin tone",
    "dark skin tone",
]

struct Emoji {
    var character: String
    var name: String
    var keywords: [String]
    /// The variants in the order of the file, with the tone of each.
    var variants: [(tone: String, character: String)] = []
    /// Where the emoji is in emoji-test.txt, for the messages.
    var lineNumber: Int
}

struct Group {
    var name: String
    var emoji: [Emoji] = []
}

/// One line of emoji-test.txt that is not a comment:
///
///     1F44D 1F3FD    ; fully-qualified     # 👍🏽 E1.0 thumbs up: medium skin tone
struct DataLine {
    var character: String
    var status: String
    var name: String

    /// nil when the line does not have that shape.
    init?(_ line: Substring) {
        let codePointsAndRest = line.split(separator: ";", maxSplits: 1)
        if codePointsAndRest.count != 2 {
            return nil
        }
        // The emoji is made from the code points and not taken from the comment, which is
        // only there for people to read.
        var character = ""
        for hexadecimal in codePointsAndRest[0].split(separator: " ") {
            guard let value = UInt32(hexadecimal, radix: 16),
                let scalar = Unicode.Scalar(value)
            else {
                return nil
            }
            character.unicodeScalars.append(scalar)
        }

        let statusAndComment = codePointsAndRest[1].split(separator: "#", maxSplits: 1)
        if statusAndComment.count != 2 {
            return nil
        }
        let status = statusAndComment[0].trimmingCharacters(in: .whitespaces)

        // The emoji as it is drawn, the version that added it and the name.
        let comment = statusAndComment[1].trimmingCharacters(in: .whitespaces)
        let commentParts = comment.split(separator: " ", maxSplits: 2)
        if commentParts.count != 3 || !commentParts[1].hasPrefix("E") {
            return nil
        }

        self.character = character
        self.status = status
        self.name = String(commentParts[2])
    }
}

let emojiTestText: String
do {
    emojiTestText = try String(contentsOfFile: emojiTestPath, encoding: .utf8)
} catch {
    fail("\(emojiTestPath) could not be read: \(error.localizedDescription)")
}

var emojiVersion: String?
var groups: [Group] = []
var isInComponentGroup = false
/// Where each emoji is, by its name, so that its toned variants further down can find it: the
/// index of its group and its index in the group.
var positionsByName: [String: (group: Int, index: Int)] = [:]

let emojiTestLines = emojiTestText.split(separator: "\n", omittingEmptySubsequences: false)
for (offset, line) in emojiTestLines.enumerated() {
    let lineNumber = offset + 1
    let place = "emoji-test.txt, line \(lineNumber)"

    let versionPrefix = "# Version: "
    if line.hasPrefix(versionPrefix) {
        emojiVersion = String(line.dropFirst(versionPrefix.count))
        continue
    }
    let groupPrefix = "# group: "
    if line.hasPrefix(groupPrefix) {
        let groupName = String(line.dropFirst(groupPrefix.count))
        // The tones and hair styles on their own, which are no emoji to pick.
        isInComponentGroup = groupName == "Component"
        if !isInComponentGroup {
            groups.append(Group(name: groupName))
        }
        continue
    }
    if line.isEmpty || line.hasPrefix("#") {
        continue
    }

    guard let dataLine = DataLine(line) else {
        fail("\(place) is not a line of code points, a status and a name.")
    }
    // The other forms of an emoji, which lack a U+FE0F somewhere, and the components.
    if dataLine.status != "fully-qualified" || isInComponentGroup {
        continue
    }
    if groups.isEmpty {
        fail("\(place) comes before the first group.")
    }
    let groupIndex = groups.count - 1

    let name = dataLine.name
    if name.contains("\t") || name.contains("|") {
        fail("\(place): the name \"\(name)\" has a tab or a \"|\".")
    }

    // "thumbs up: medium skin tone" is a variant of "thumbs up", and "man: light skin tone,
    // red hair" one of "man: red hair". The parts after the colon that are not tones belong
    // to the name of the emoji it is a variant of.
    var tones: [String] = []
    var baseName = name
    if let colon = name.range(of: ": ") {
        var otherParts: [String] = []
        for part in name[colon.upperBound...].components(separatedBy: ", ") {
            if part.hasSuffix("skin tone") {
                tones.append(part)
            } else {
                otherParts.append(part)
            }
        }
        if otherParts.isEmpty {
            baseName = String(name[..<colon.lowerBound])
        } else {
            baseName = name[..<colon.lowerBound] + ": " + otherParts.joined(separator: ", ")
        }
    }

    if tones.isEmpty {
        var lookupKey = ""
        for scalar in dataLine.character.unicodeScalars where scalar != "\u{FE0F}" {
            lookupKey.unicodeScalars.append(scalar)
        }
        guard let cldrKeywords = keywordsByEmoji[lookupKey] else {
            fail("\(place): CLDR has no keywords for \(dataLine.character) \(name).")
        }

        let nameWords = Set(words(of: name))
        var keywords: [String] = []
        for keyword in cldrKeywords {
            if keyword.contains("\t") || keyword.contains("|") {
                fail("\(place): the keyword \"\(keyword)\" of \(name) has a tab or a \"|\".")
            }
            let keywordWords = words(of: keyword)
            if keywordWords.allSatisfy(nameWords.contains) {
                continue
            }
            keywords.append(keyword)
        }
        if let code = countryCode(of: dataLine.character) {
            keywords.append(code)
            if let alias = countryCodeAliases[code] {
                keywords.append(alias)
            }
        }

        let emoji = Emoji(
            character: dataLine.character, name: name, keywords: keywords,
            lineNumber: lineNumber)
        positionsByName[name] = (group: groupIndex, index: groups[groupIndex].emoji.count)
        groups[groupIndex].emoji.append(emoji)
        continue
    }

    // Two people of different tones. The picker offers one tone for all of them.
    let firstTone = tones[0]
    if tones.contains(where: { $0 != firstTone }) {
        continue
    }
    if !toneNames.contains(firstTone) {
        fail("\(place): \"\(firstTone)\" is not one of the five tones.")
    }
    guard let position = positionsByName[baseName] else {
        fail("\(place): \(name) is a variant of \"\(baseName)\", which does not come before it.")
    }
    groups[position.group].emoji[position.index].variants.append(
        (tone: firstTone, character: dataLine.character))
}

guard let emojiVersion else {
    fail("\(emojiTestPath) has no \"# Version:\" line.")
}

// MARK: Output

var output = ""
output += "@source\tUnicode emoji-test.txt \(emojiVersion) and CLDR \(cldrVersion) annotations."
output += " Generated by Scripts/update-emoji-data.sh. Do not edit.\n"

for group in groups {
    output += "@group\t\(group.name)\n"
    for emoji in group.emoji {
        var columns = [emoji.character, emoji.name, emoji.keywords.joined(separator: "|")]

        if !emoji.variants.isEmpty {
            var variantTones: [String] = []
            var variantCharacters: [String] = []
            for variant in emoji.variants {
                variantTones.append(variant.tone)
                variantCharacters.append(variant.character)
            }
            // The picker's skin tone setting picks the variant by its place in this column.
            if variantTones != toneNames {
                fail(
                    "emoji-test.txt, line \(emoji.lineNumber): \(emoji.name) has the tones "
                        + "\(variantTones.joined(separator: ", ")) and not the five from light "
                        + "to dark.")
            }
            columns.append(variantCharacters.joined(separator: " "))
        }

        output += columns.joined(separator: "\t") + "\n"
    }
}

FileHandle.standardOutput.write(Data(output.utf8))
