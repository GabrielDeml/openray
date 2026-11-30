import Foundation
import Testing

import OpenRayCore

@MainActor @Suite(.timeLimit(.minutes(1))) struct EmojiSourceTests {
    private let emojiFeature = FeatureID(rawValue: "emoji")

    private func items(of source: EmojiSource) async -> [[SearchItem]] {
        var yielded: [[SearchItem]] = []
        for await items in source.indexedItems() {
            yielded.append(items)
        }
        return yielded
    }

    @Test func sourceIsInline() {
        let source = EmojiSource()

        #expect(source.id == SourceID(rawValue: "emoji"))
        #expect(source.latency == .inline)
    }

    @Test func searchEmojiIsTheOneCommandAndIsYieldedOnce() async throws {
        let yielded = await items(of: EmojiSource())

        #expect(yielded.count == 1)
        let command = try #require(yielded.first?.first)
        #expect(yielded.first?.count == 1)
        #expect(command.title == "Search Emoji")
        #expect(command.alternateNames.map(\.text) == ["Emoji Picker", "Emoticons", "Smileys"])
        #expect(command.icon == .symbol("face.smiling"))
        #expect(command.kindLabel == "Command")
        #expect(command.actions.count == 1)
    }

    // Stored overrides, aliases, hotkeys and usage rows are keyed by these names, so they must
    // not change.
    @Test func commandAndScreenKeepTheirNames() async throws {
        let command = try #require(await items(of: EmojiSource()).first?.first)

        #expect(command.id.rawValue == "command:emoji.search")
        #expect(EmojiSource.feature == emojiFeature)
        #expect(
            EmojiSource.pickerScreenRequest(openedByHotKey: false)
                == ScreenRequest(feature: emojiFeature, screen: "picker"))
        #expect(
            EmojiSource.pickerScreenRequest(openedByHotKey: true)
                == ScreenRequest(feature: emojiFeature, screen: "picker", argument: "hotkey"))
    }

    @Test func commandOpensThePickerAndTabDoesToo() async throws {
        let command = try #require(await items(of: EmojiSource()).first?.first)
        let action = try #require(command.actions.first)

        let outcome = try await action.perform(FakeActionContext())

        let picker = EmojiSource.pickerScreenRequest(openedByHotKey: false)
        #expect(outcome == .push(picker))
        #expect(command.tabTarget == picker)
    }

    // So that leaving the picker closes the launcher, and does not show root search.
    @Test func commandRunByItsHotkeySaysSoInTheRequest() async throws {
        let command = try #require(await items(of: EmojiSource()).first?.first)
        let action = try #require(command.actions.first)
        let pressOfTheHotkey = FakeActionContext()
        pressOfTheHotkey.startedByHotKey = true

        let outcome = try await action.perform(pressOfTheHotkey)

        #expect(outcome == .push(EmojiSource.pickerScreenRequest(openedByHotKey: true)))
        #expect(command.tabTarget == EmojiSource.pickerScreenRequest(openedByHotKey: false))
    }
}

@MainActor @Suite struct EmojiPreferencesTests {
    private let store = InMemoryPreferencesStore()

    @Test func skinToneIsTheStandardYellowUnlessToldOtherwise() {
        #expect(Preferences(store: store).emojiSkinTone == .standard)
    }

    @Test func skinToneRoundTrips() {
        let preferences = Preferences(store: store)

        preferences.emojiSkinTone = .mediumDark

        #expect(Preferences(store: store).emojiSkinTone == .mediumDark)
    }

    // `defaults read` shows the tone's name, and a name is what a later version will find
    // there.
    @Test func skinToneIsStoredAsAPlainStringUnderItsName() {
        store.set(EmojiSkinTone.mediumLight, for: .emojiSkinTone)

        #expect(PreferenceKey<EmojiSkinTone>.emojiSkinTone.name == "emoji.skinTone")
        let toneAsText = PreferenceKey(name: "emoji.skinTone", defaultValue: "")
        #expect(store.value(for: toneAsText) == "mediumLight")
    }
}
