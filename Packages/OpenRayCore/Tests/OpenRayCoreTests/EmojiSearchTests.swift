import Foundation
import Testing

@testable import OpenRayCore

/// A catalog of the emoji in `lines`, one per line as `emoji.tsv` has them, in one group.
private func catalog(_ lines: [String]) throws -> EmojiCatalog {
    var text = "@group\tTest\n"
    for line in lines {
        text += line + "\n"
    }
    return try EmojiCatalog(tsv: text)
}

@Suite struct EmojiSearchTests {
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func names(
        found query: String, in catalog: EmojiCatalog, usage: UsageSnapshot = UsageSnapshot()
    ) -> [String] {
        catalog.search(query, usage: usage, now: now).map(\.name)
    }

    // MARK: Where a word is found
    //
    // In each of these the emoji that should win is listed last and has the longer name, so
    // only its score can put it first.

    @Test func wholeNameGoesAboveTheSameWordsInAnotherOrder() throws {
        let emoji = try catalog(["🚒\tengine fire\t", "🔥\tfire engine\t"])

        #expect(names(found: "fire engine", in: emoji) == ["fire engine", "engine fire"])
    }

    @Test func wordOfTheNameGoesAboveAKeyword() throws {
        let emoji = try catalog(["🐈\tcat\tdog", "🐕\tbig brown dog\t"])

        #expect(names(found: "dog", in: emoji) == ["big brown dog", "cat"])
    }

    @Test func keywordGoesAboveTheStartOfAWordOfTheName() throws {
        let emoji = try catalog(["🏠\tdoghouse\t", "🐈\tbig red cat\tdog"])

        #expect(names(found: "dog", in: emoji) == ["big red cat", "doghouse"])
    }

    @Test func startOfAWordOfTheNameGoesAboveTheStartOfAKeyword() throws {
        let emoji = try catalog(["🐈\tcat\tdoghouse", "🏠\tbig doghouse roof\t"])

        #expect(names(found: "dog", in: emoji) == ["big doghouse roof", "cat"])
    }

    @Test func startOfAKeywordGoesAboveAWordFoundInsideAnother() throws {
        let emoji = try catalog(["🌭\thotdog\t", "🐈\tbig red cat\tdogs"])

        #expect(names(found: "dog", in: emoji) == ["big red cat", "hotdog"])
    }

    @Test func wordIsFoundInsideAnotherOnlyFromThreeCharactersOn() throws {
        let emoji = try catalog(["❤️\tred heart\tlove", "🌭\thot dog\tsausage"])

        #expect(names(found: "art", in: emoji) == ["red heart"])
        #expect(names(found: "ove", in: emoji) == ["red heart"])
        #expect(names(found: "ar", in: emoji).isEmpty)
        #expect(names(found: "us", in: emoji).isEmpty)
    }

    @Test func everyWordOfTheQueryHasToBeFound() throws {
        let emoji = try catalog(["🍎\tred apple\tfruit", "🍏\tgreen apple\tfruit", "❤️\tred heart\t"])

        #expect(names(found: "red apple", in: emoji) == ["red apple"])
        #expect(names(found: "apple red", in: emoji) == ["red apple"])
        #expect(names(found: "fruit red", in: emoji) == ["red apple"])
        #expect(names(found: "red banana", in: emoji).isEmpty)
    }

    // The first is found by its name and a keyword, (0.95 + 0.9) / 2, the second by the
    // start of two words of its name, 0.85.
    @Test func qualityIsTheMeanOverTheWordsOfTheQuery() throws {
        let emoji = try catalog(["🐟\tbigger catfish\t", "🐈\tsmall cat toy\tbig"])

        #expect(names(found: "big cat", in: emoji) == ["small cat toy", "bigger catfish"])
    }

    @Test func sameScoreGoesToTheCatalogOrder() throws {
        let emoji = try catalog(["🎩\tdog with a hat\t", "🐶\tsad dog\t", "🐕\thappy dog\t"])

        #expect(names(found: "dog", in: emoji) == ["dog with a hat", "sad dog", "happy dog"])
    }

    // MARK: Common emoji

    @Test func commonEmojiGoesAboveAnEqualMatch() throws {
        let emoji = try catalog(["🩷\tpink heart\t", "💖\tsparkling heart\t", "❤️\tred heart\t"])

        #expect(names(found: "heart", in: emoji) == ["red heart", "sparkling heart", "pink heart"])
    }

    // ❤️ is second on the list and adds almost 0.1 to a word found inside another, which still
    // leaves it far below the start of a word of a name.
    @Test func commonUseDoesNotLiftALooseMatchOverAGoodOne() throws {
        let emoji = try catalog(["❤️\tred heart\t", "🎨\tartist palette\t"])

        #expect(names(found: "art", in: emoji) == ["artist palette", "red heart"])
    }

    @Test func bonusFallsEvenlyFromTheFirstOfTheListToTheLast() throws {
        let count = Double(CommonEmoji.mostUsedFirst.count)
        let first = try #require(CommonEmoji.mostUsedFirst.first)
        let second = CommonEmoji.mostUsedFirst[1]
        let last = try #require(CommonEmoji.mostUsedFirst.last)

        #expect(CommonEmoji.bonusByCharacter[first] == 0.1)
        let secondBonus = try #require(CommonEmoji.bonusByCharacter[second])
        #expect(abs(secondBonus - 0.1 * (count - 1) / count) < 1e-12)
        let lastBonus = try #require(CommonEmoji.bonusByCharacter[last])
        #expect(abs(lastBonus - 0.1 / count) < 1e-12)
        #expect(CommonEmoji.bonusByCharacter["🩷"] == nil)
    }

    // MARK: The query

    @Test func caseDiacriticsAndWidthDoNotMatter() throws {
        let emoji = try catalog(["🇨🇮\tflag: Côte d’Ivoire\tci", "🐕\tdog\t"])

        #expect(names(found: "CÔTE", in: emoji) == ["flag: Côte d’Ivoire"])
        #expect(names(found: "cote", in: emoji) == ["flag: Côte d’Ivoire"])
        #expect(names(found: "ｄｏｇ", in: emoji) == ["dog"])
    }

    // The data writes the apostrophe as U+2019 and a keyboard types U+0027.
    @Test func apostrophesDoNotMatter() throws {
        let emoji = try catalog(["🕒\tthree o’clock\t", "🚹\tmen’s room\tma’am"])

        #expect(names(found: "three o'clock", in: emoji) == ["three o’clock"])
        #expect(names(found: "three o’clock", in: emoji) == ["three o’clock"])
        #expect(names(found: "oclock", in: emoji) == ["three o’clock"])
        #expect(names(found: "men's room", in: emoji) == ["men’s room"])
        #expect(names(found: "mens", in: emoji) == ["men’s room"])
        #expect(names(found: "ma'am", in: emoji) == ["men’s room"])
    }

    @Test(arguments: ["thumbs-up", "thumbs up", "  thumbs   up ", "thumbs, up", "thumbs:up"])
    func wordsEndAtSpacesColonsCommasAndHyphens(_ query: String) throws {
        let emoji = try catalog(["👍\tthumbs up\t+1", "👎\tthumbs down\t-1"])

        #expect(names(found: query, in: emoji) == ["thumbs up"])
    }

    // "-1" is one word and not "1", which would find the keycap by its name first.
    @Test func keywordOfSymbolsIsFoundAsTyped() throws {
        let emoji = try catalog([
            "1️⃣\tkeycap: 1\t", "👍\tthumbs up\t+1", "👎\tthumbs down\t-1",
            "💯\thundred points\t100|a+",
        ])

        #expect(names(found: "+1", in: emoji) == ["thumbs up"])
        #expect(names(found: "-1", in: emoji) == ["thumbs down"])
        #expect(names(found: "100", in: emoji) == ["hundred points"])
        #expect(names(found: "a+", in: emoji) == ["hundred points"])
    }

    @Test(arguments: ["", "   ", " - ", ":", ","])
    func queryWithoutWordsFindsNothing(_ query: String) throws {
        let emoji = try catalog(["👍\tthumbs up\t+1"])

        #expect(names(found: query, in: emoji).isEmpty)
    }

    // MARK: Usage

    @Test func pickedEmojiGoesAboveAnEqualMatch() throws {
        let emoji = try catalog(["🐶\tsad dog\t", "🐕\thappy dog\t"])
        var usage = UsageSnapshot()
        usage.record(pick: .emoji("🐕"), query: "", at: now)

        #expect(names(found: "dog", in: emoji, usage: usage) == ["happy dog", "sad dog"])
    }

    @Test func emojiPickedForATextGoesFirstForThatText() throws {
        let emoji = try catalog(["🩷\tpink heart\t", "🤍\twhite heart\tlove"])
        var usage = UsageSnapshot()
        usage.record(pick: .emoji("🤍"), query: "heart", at: now)

        #expect(names(found: "heart", in: emoji) == ["pink heart", "white heart"])
        #expect(names(found: "heart", in: emoji, usage: usage) == ["white heart", "pink heart"])
    }

    // A pick adds at most 0.4, and a word found inside another scores 0.5 below a word of
    // the name.
    @Test func usageDoesNotLiftALooseMatchOverAGoodOne() throws {
        let emoji = try catalog(["🌭\thotdog\t", "🐕\tbig dog\t"])
        var usage = UsageSnapshot()
        for minute in 0..<50 {
            usage.record(
                pick: .emoji("🌭"), query: "dog", at: now.addingTimeInterval(-60 * Double(minute)))
        }

        #expect(names(found: "dog", in: emoji, usage: usage) == ["big dog", "hotdog"])
    }

    // MARK: The bundled emoji
    //
    // What real queries find in the data that ships. The data changes with Unicode, so these
    // ask for what a person would expect near the top and not for the whole list.

    @Test func everyCommonEmojiIsInTheBundledCatalogOnce() async throws {
        let emoji = try await EmojiCatalog.bundled { _ in true }

        var seen: Set<String> = []
        for character in CommonEmoji.mostUsedFirst {
            #expect(
                emoji.emoji(withID: .emoji(character)) != nil, "\(character) is not in the data")
            #expect(seen.insert(character).inserted, "\(character) is on the list twice")
        }
    }

    @Test func realQueriesFindWhatAPersonExpects() async throws {
        let emoji = try await EmojiCatalog.bundled { _ in true }

        func first(_ query: String) -> String? {
            emoji.search(query, usage: UsageSnapshot(), now: now).first?.character
        }
        #expect(first("heart") == "❤️")
        #expect(first("love") == "❤️")
        #expect(first("lol") == "😂")
        #expect(first("cry") == "😭")
        #expect(first("kiss") == "😘")
        #expect(first("fire") == "🔥")
        #expect(first("thumbs") == "👍")
        #expect(first("thumbs-up") == "👍")
        #expect(first("+1") == "👍")
        #expect(first("-1") == "👎")
        #expect(first("100") == "💯")
        #expect(first("party") == "🎉")
        #expect(first("check") == "✅")
        #expect(first("us") == "🇺🇸")
        #expect(first("usa") == "🇺🇸")
        #expect(first("uk") == "🇬🇧")
        #expect(first("côte") == "🇨🇮")
        #expect(first("cote") == "🇨🇮")
        #expect(first("cote d'ivoire") == "🇨🇮")
        #expect(first("three o'clock") == "🕒")
        #expect(first("mens room") == "🚹")
    }

    // The common smiling faces all have "smile" as a keyword, so the list orders them, and on
    // it 🥰 and 😍 come before 😊. Without the list 😼 cat with wry smile was first, by its name.
    @Test func realQueryForSmilePutsCommonSmilingFacesFirst() async throws {
        let emoji = try await EmojiCatalog.bundled { _ in true }

        let smiles = emoji.search("smile", usage: UsageSnapshot(), now: now)
        let firstThree = smiles.prefix(3).map(\.character)
        #expect(firstThree.contains("😊"))
        #expect(!firstThree.contains("😼"))
    }

    @Test func realQueriesOfSeveralWordsFindOnlyWhatHasThemAll() async throws {
        let emoji = try await EmojiCatalog.bundled { _ in true }

        let flags = emoji.search("flag united", usage: UsageSnapshot(), now: now)
        #expect(Set(flags.map(\.character)) == ["🇬🇧", "🇺🇳", "🇺🇸", "🇦🇪"])

        let crying = emoji.search("cry laugh", usage: UsageSnapshot(), now: now)
        #expect(Set(crying.map(\.character)) == ["😂", "🤣"])
    }

    // One pick adds about 0.12, a third of the affinity weight and a quarter of the frecency
    // weight, which is more than ❤️ gets for being second on the list.
    @Test func emojiPickedForARealQueryGoesAboveACommonOne() async throws {
        let emoji = try await EmojiCatalog.bundled { _ in true }
        var usage = UsageSnapshot()
        usage.record(pick: .emoji("🩷"), query: "heart", at: now)

        let hearts = emoji.search("heart", usage: usage, now: now)
        let firstTwo = hearts.prefix(2).map(\.character)
        #expect(firstTwo == ["🩷", "❤️"])
    }
}
