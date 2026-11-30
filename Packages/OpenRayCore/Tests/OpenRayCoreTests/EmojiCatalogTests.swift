import Foundation
import Testing

import OpenRayCore

/// Two groups as `Scripts/emoji-data.swift` writes them: an emoji with keywords, the keycap
/// that begins with "#" and has none, and one with skin tones.
private let smallFile = """
    @source\tA file for the tests.
    @group\tSmileys & Emotion
    😀\tgrinning face\tcheerful|grin
    #️⃣\tkeycap: #\t
    @group\tPeople & Body
    👍\tthumbs up\t+1|good\t👍🏻 👍🏼 👍🏽 👍🏾 👍🏿

    """

private let thumbsUp = Emoji(
    character: "👍", name: "thumbs up", keywords: ["+1", "good"],
    toneVariants: ["👍🏻", "👍🏼", "👍🏽", "👍🏾", "👍🏿"])

@Suite struct EmojiCatalogTests {
    // MARK: The parser

    @Test func emojiLinesAreReadIntoTheGroupAboveThem() throws {
        let catalog = try EmojiCatalog(tsv: smallFile)

        #expect(catalog.groups.count == 2)
        let smileys = catalog.groups[0]
        #expect(smileys.name == "Smileys & Emotion")
        #expect(
            smileys.emoji == [
                Emoji(character: "😀", name: "grinning face", keywords: ["cheerful", "grin"]),
                Emoji(character: "#️⃣", name: "keycap: #", keywords: []),
            ])
        let people = catalog.groups[1]
        #expect(people.name == "People & Body")
        #expect(people.emoji == [thumbsUp])
    }

    @Test func keycapLineIsAnEmojiAndNotAComment() throws {
        let catalog = try EmojiCatalog(tsv: "@group\tSymbols\n#️⃣\tkeycap: #\t\n")

        let keycap = try #require(catalog.emoji(withID: .emoji("#️⃣")))
        #expect(keycap.name == "keycap: #")
        #expect(keycap.keywords.isEmpty)
    }

    @Test(arguments: [
        ("😀\tgrinning face\tgrin\n", EmojiCatalogError.emojiBeforeFirstGroup(line: 1)),
        ("@group\tSmileys & Emotion\n😀\tgrinning face\n", .malformed(line: 2)),
        (
            "@group\tSmileys & Emotion\n😀\tgrinning face\tgrin\textra\tcolumns\n",
            .malformed(line: 2)
        ),
        ("@group\tSmileys & Emotion\n\tgrinning face\tgrin\n", .malformed(line: 2)),
        ("@group\tPeople & Body\n👍\tthumbs up\t\t👍🏻 👍🏼 👍🏽 👍🏾\n", .malformed(line: 2)),
        ("@group\n", .malformed(line: 1)),
        ("@colour\tyellow\n", .malformed(line: 1)),
        (
            "@group\tA\n😀\tgrinning face\t\n@group\tB\n😀\tgrinning face\t\n",
            .duplicateEmoji(line: 4)
        ),
        // An empty line is passed over, but it is counted.
        ("@source\tA file.\n\n@group\tA\n😀\n", .malformed(line: 4)),
        // In Swift "\r\n" is one character, so a file with CR LF line ends is one long line.
        ("@source\tA file.\r\n@group\tA\r\n😀\tgrinning face\tgrin\r\n", .malformed(line: 1)),
    ])
    func lineThatIsWrongIsNamedInTheError(text: String, error: EmojiCatalogError) {
        #expect(throws: error) { try EmojiCatalog(tsv: text) }
    }

    // MARK: Emoji

    @Test func eachToneIsTheVariantInItsPlace() {
        #expect(thumbsUp.character(in: .standard) == "👍")
        #expect(thumbsUp.character(in: .light) == "👍🏻")
        #expect(thumbsUp.character(in: .mediumLight) == "👍🏼")
        #expect(thumbsUp.character(in: .medium) == "👍🏽")
        #expect(thumbsUp.character(in: .mediumDark) == "👍🏾")
        #expect(thumbsUp.character(in: .dark) == "👍🏿")
    }

    @Test func emojiWithoutTonesIsTheSameInEveryTone() {
        let family = Emoji(character: "👨‍👩‍👧", name: "family: man, woman, girl", keywords: [])

        for tone in EmojiSkinTone.allCases {
            #expect(family.character(in: tone) == "👨‍👩‍👧")
        }
    }

    @Test func codePointsAreWrittenAsUnicodeWritesThem() {
        #expect(Emoji.codePoints(of: "👍🏽") == "U+1F44D U+1F3FD")
        // At least four digits.
        #expect(Emoji.codePoints(of: "#️⃣") == "U+0023 U+FE0F U+20E3")
    }

    // MARK: Lookup

    @Test func emojiIsFoundByTheIDOfItsBaseOnly() throws {
        let catalog = try EmojiCatalog(tsv: smallFile)

        #expect(catalog.emoji(withID: .emoji("👍")) == thumbsUp)
        #expect(catalog.emoji(withID: .emoji("👍🏽")) == nil)
        #expect(catalog.emoji(withID: .emoji("🫠")) == nil)
        #expect(catalog.emoji(withID: ItemID(.snippet, "👍")) == nil)
    }

    // MARK: What can be drawn

    @Test func emojiThatCannotBeDrawnIsLeftOut() throws {
        let catalog = try EmojiCatalog(tsv: smallFile)

        let kept = catalog.keeping { $0 != "😀" }

        #expect(kept.groups.map(\.name) == ["Smileys & Emotion", "People & Body"])
        #expect(kept.groups[0].emoji.map(\.character) == ["#️⃣"])
        #expect(kept.emoji(withID: .emoji("😀")) == nil)
        #expect(kept.emoji(withID: .emoji("👍")) == thumbsUp)
    }

    @Test func emojiWithOneToneThatCannotBeDrawnLosesAllItsTones() throws {
        let catalog = try EmojiCatalog(tsv: smallFile)

        let kept = catalog.keeping { $0 != "👍🏾" }

        let thumbs = try #require(kept.emoji(withID: .emoji("👍")))
        #expect(thumbs.toneVariants.isEmpty)
        #expect(thumbs.character(in: .dark) == "👍")
        #expect(thumbs.name == "thumbs up")
        #expect(thumbs.keywords == ["+1", "good"])
        #expect(kept.groups[1].emoji == [thumbs])
    }

    @Test func groupStaysWhenNoneOfItsEmojiCanBeDrawn() throws {
        let catalog = try EmojiCatalog(tsv: smallFile)

        let kept = catalog.keeping { !$0.hasPrefix("👍") }

        #expect(kept.groups.map(\.name) == ["Smileys & Emotion", "People & Body"])
        #expect(kept.groups[1].emoji.isEmpty)
    }

    // MARK: The bundled file

    @Test func bundledFileHasTheNineGroupsInUnicodesOrder() async throws {
        let catalog = try await EmojiCatalog.bundled(canDraw: { _ in true })

        #expect(
            catalog.groups.map(\.name) == [
                "Smileys & Emotion", "People & Body", "Animals & Nature", "Food & Drink",
                "Travel & Places", "Activities", "Objects", "Symbols", "Flags",
            ])
        for group in catalog.groups {
            #expect(!group.emoji.isEmpty, "\(group.name)")
        }
    }

    @Test func bundledFileHasEveryEmojiOnceAndFiveTonesForEveryTonedOne() async throws {
        let catalog = try await EmojiCatalog.bundled(canDraw: { _ in true })

        var characters: Set<String> = []
        var duplicates: [String] = []
        var tonedCount = 0
        for group in catalog.groups {
            for emoji in group.emoji {
                if !emoji.toneVariants.isEmpty {
                    tonedCount += 1
                    #expect(emoji.toneVariants.count == 5, "\(emoji.name)")
                }
                for character in [emoji.character] + emoji.toneVariants {
                    if !characters.insert(character).inserted {
                        duplicates.append(character)
                    }
                }
            }
        }
        #expect(duplicates.isEmpty)
        // Emoji 18.0 has 332 emoji with tones, counting the hair styles of man, woman and
        // person on their own. It is a new count when the data is updated.
        #expect(tonedCount == 332)
    }

    @Test func bundledFileHasTheEmojiThatTheRulesOfTheGeneratorAreAbout() async throws {
        let catalog = try await EmojiCatalog.bundled(canDraw: { _ in true })

        let thumbs = try #require(catalog.emoji(withID: .emoji("👍")))
        #expect(thumbs.name == "thumbs up")
        #expect(thumbs.toneVariants == ["👍🏻", "👍🏼", "👍🏽", "👍🏾", "👍🏿"])

        // Several people of one tone, in the form that Unicode lists for it.
        let holdingHands = try #require(catalog.emoji(withID: .emoji("🧑‍🤝‍🧑")))
        #expect(holdingHands.character(in: .medium) == "🧑🏽‍🤝‍🧑🏽")

        // A hair style is a cell of its own, with tones of its own.
        let redHair = try #require(catalog.emoji(withID: .emoji("👨‍🦰")))
        #expect(redHair.name == "man: red hair")
        #expect(redHair.character(in: .dark) == "👨🏿‍🦰")

        let flag = try #require(catalog.emoji(withID: .emoji("🇺🇸")))
        #expect(flag.name == "flag: United States")
        #expect(flag.keywords.contains("us"))
        #expect(flag.keywords.contains("usa"))

        let keycap = try #require(catalog.emoji(withID: .emoji("#️⃣")))
        #expect(keycap.name == "keycap: #")

        // Found in CLDR without its U+FE0F, and with it here.
        let heart = try #require(catalog.emoji(withID: .emoji("❤️")))
        #expect(heart.keywords.contains("love"))

        // Emoji 18.0, the version of the data.
        #expect(catalog.emoji(withID: .emoji("🫝"))?.name == "pickle")
    }

    @Test func bundledFileLeavesOutWhatCannotBeDrawn() async throws {
        let catalog = try await EmojiCatalog.bundled(canDraw: { $0 != "🫝" })

        #expect(catalog.emoji(withID: .emoji("🫝")) == nil)
        #expect(catalog.emoji(withID: .emoji("🥒")) != nil)
    }
}
