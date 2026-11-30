import Foundation
import Testing

import OpenRayCore

/// Counts how often the picker asked for the Emoji settings.
@MainActor private final class SettingsOpener {
    private(set) var openCount = 0

    func open() {
        openCount += 1
    }
}

private func at(_ section: Int, _ index: Int) -> EmojiGrid.Position {
    EmojiGrid.Position(section: section, index: index)
}

private let allActionTitles = [
    "Paste Emoji", "Copy Emoji", "Copy Emoji Name", "Copy Code Points", "Change Skin Tone…",
]

// The picker follows the search field from a task of its own, a moment after the text has
// changed, so a test that types waits for the grid to answer. The time limit only stops a
// test that would otherwise wait for ever.
@MainActor @Suite(.timeLimit(.minutes(1))) struct EmojiPickerModelTests {
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private let store = InMemoryUsageStore()
    private let settings = SettingsOpener()

    /// An open picker: its model, and the context that stands in for the shell.
    private typealias Picker = (model: EmojiPickerModel, context: FakeScreenContext)

    /// The picker as the feature makes it when the screen is pushed.
    private func openPicker(
        on library: EmojiLibrary, skinTone: EmojiSkinTone = .standard,
        openedByHotKey: Bool = false
    ) -> Picker {
        let request = EmojiSource.pickerScreenRequest(openedByHotKey: openedByHotKey)
        let context = FakeScreenContext(request: request)
        let now = now
        let settings = settings
        let model = EmojiPickerModel(
            library: library, skinTone: skinTone, context: context, now: { now }
        ) {
            settings.open()
        }
        context.model = model
        return (model, context)
    }

    /// Types the text as the shell does, through the stream, and waits for the grid that
    /// answers it. Every new grid asks to scroll to the top.
    private func type(_ text: String, on picker: Picker) async {
        let serialBefore = picker.model.scrollRequest?.serial
        picker.context.type(text)
        await waitUntil { picker.model.scrollRequest?.serial != serialBefore }
    }

    /// Gives the picker's tasks every chance to do what they should not do.
    private func settle() async {
        for _ in 0..<200 {
            await Task.yield()
        }
    }

    /// The emoji of each section, as the grid shows them.
    private func characters(in model: EmojiPickerModel) -> [[String]] {
        var characters: [[String]] = []
        for section in model.grid.sections {
            characters.append(section.emoji.map(\.character))
        }
        return characters
    }

    private func titles(of context: FakeScreenContext) -> [String] {
        context.screenActions.map(\.title)
    }

    /// Runs the screen's action of that title, as Return, a shortcut or ⌘K would.
    private func perform(_ title: String, on context: FakeScreenContext) async throws
        -> ActionOutcome
    {
        let action = try #require(context.screenActions.first { $0.title == title })
        return try await action.perform(context.fakeActionContext)
    }

    private func frecency(of character: String, in library: EmojiLibrary) -> Double {
        library.usage.frecency(of: .emoji(character), at: now)
    }

    // MARK: The empty field

    @Test func emptyFieldShowsTheGroupsInOrderWithTheFirstEmojiSelected() async {
        let library = await makeLoadedLibrary(usage: store)

        let (model, _) = openPicker(on: library)

        #expect(
            model.grid.sections.map(\.title) == [
                "Smileys & Emotion", "People & Body", "Travel & Places",
            ])
        #expect(characters(in: model)[1] == ["👋", "👍"])
        #expect(model.grid.columns == 8)
        #expect(model.selection == at(0, 0))
        #expect(model.selectedEmoji?.character == "😀")
    }

    @Test func openingWithEmojiToShowScrollsToTheTopAndListsTheActions() async {
        let library = await makeLoadedLibrary(usage: store)

        let (model, context) = openPicker(on: library)

        #expect(model.message == nil)
        #expect(model.scrollRequest?.target == .top)
        #expect(titles(of: context) == allActionTitles)
    }

    @Test func frequentlyUsedComesFirstWithTheMostPickedEmoji() async {
        await store.record(pick: .emoji("👍"), query: "", at: now)
        await store.record(pick: .emoji("🔥"), query: "", at: now)
        await store.record(pick: .emoji("🔥"), query: "fire", at: now)
        // An emoji this catalog does not have, as after a Unicode version that removed it.
        await store.record(pick: .emoji("🫥"), query: "", at: now)
        let library = await makeLoadedLibrary(usage: store)

        let (model, _) = openPicker(on: library)

        #expect(
            model.grid.sections.map(\.title) == [
                "Frequently Used", "Smileys & Emotion", "People & Body", "Travel & Places",
            ])
        #expect(characters(in: model)[0] == ["🔥", "👍"])
        #expect(model.selectedEmoji?.character == "🔥")
    }

    @Test func frequentlyUsedHasAtMostTwoRows() async {
        var file = "@group\tSymbols\n"
        for index in 0..<20 {
            file += "x\(index)\tsymbol \(index)\t\n"
            let pickedAt = now.addingTimeInterval(-60 * Double(index))
            await store.record(pick: .emoji("x\(index)"), query: "", at: pickedAt)
        }
        let library = await makeLoadedLibrary(usage: store, file: file)

        let (model, _) = openPicker(on: library)

        // The most recent picks, most recent first.
        let frequentlyUsed = model.grid.sections[0]
        #expect(frequentlyUsed.title == "Frequently Used")
        #expect(frequentlyUsed.emoji.count == 16)
        #expect(frequentlyUsed.emoji.first?.character == "x0")
        #expect(frequentlyUsed.emoji.last?.character == "x15")
        #expect(
            model.grid.rows.prefix(4).map(\.id) == [
                "frequently-used-header", "frequently-used-0", "frequently-used-1",
                "Symbols-header",
            ])
    }

    @Test func frequentlyUsedStaysAsItWasWhileThePickerIsOpen() async throws {
        await store.record(pick: .emoji("🔥"), query: "", at: now)
        let library = await makeLoadedLibrary(usage: store)
        let picker = openPicker(on: library)
        let thumbsUp = try #require(library.catalog?.emoji(withID: .emoji("👍")))

        library.recordPick(of: thumbsUp, query: "", at: now)
        library.recordPick(of: thumbsUp, query: "", at: now)
        await type("fire", on: picker)
        await type("", on: picker)

        #expect(picker.model.grid.sections.first?.title == "Frequently Used")
        #expect(characters(in: picker.model)[0] == ["🔥"])
    }

    @Test func frequentlyUsedDoesNotComeLaterWhenItWasNotThereAtFirst() async throws {
        let library = await makeLoadedLibrary(usage: store)
        let picker = openPicker(on: library)
        let fire = try #require(library.catalog?.emoji(withID: .emoji("🔥")))

        library.recordPick(of: fire, query: "", at: now)
        await type("f", on: picker)
        await type("", on: picker)

        #expect(picker.model.grid.sections.first?.title == "Smileys & Emotion")
    }

    @Test func blankTextShowsTheGroupsToo() async {
        let library = await makeLoadedLibrary(usage: store)
        let picker = openPicker(on: library)

        await type("   ", on: picker)

        #expect(picker.model.grid.sections.count == 3)
        #expect(picker.model.grid.sections.first?.title == "Smileys & Emotion")
    }

    // MARK: Typing

    @Test func typedTextShowsTheMatchesInOneSectionWithoutAHeader() async {
        let library = await makeLoadedLibrary(usage: store)
        let picker = openPicker(on: library)

        await type("fire", on: picker)

        #expect(characters(in: picker.model) == [["🔥", "🚒"]])
        #expect(picker.model.grid.sections.first?.title == nil)
        #expect(picker.model.grid.rows.map(\.id) == ["matches-0"])
        #expect(picker.model.selection == at(0, 0))
        #expect(picker.model.message == nil)
    }

    @Test func newTextSelectsTheFirstEmojiAndScrollsToTheTop() async {
        let library = await makeLoadedLibrary(usage: store)
        let picker = openPicker(on: library)
        await type("face", on: picker)
        _ = picker.model.handleIntent(.moveSelectionSideways(2))
        #expect(picker.model.selection == at(0, 2))

        await type("face with", on: picker)

        #expect(picker.model.selection == at(0, 0))
        #expect(picker.model.scrollRequest?.target == .top)
    }

    @Test func textThatFindsNothingSaysNoResultsAndListsNoActions() async {
        let library = await makeLoadedLibrary(usage: store)
        let picker = openPicker(on: library)

        await type("zzz", on: picker)

        #expect(picker.model.grid.rows.isEmpty)
        #expect(picker.model.selection == nil)
        #expect(picker.model.selectedEmoji == nil)
        #expect(picker.model.message == "No Results")
        #expect(titles(of: picker.context).isEmpty)

        await type("fire", on: picker)

        #expect(picker.model.message == nil)
        #expect(titles(of: picker.context) == allActionTitles)
    }

    // MARK: Arrows

    // Ten faces: 😀 to 😂 in the first row, 🙂 🙃 in the second. Then 👋 👍, then 🔥 🚒.
    @Test func arrowsMoveThroughTheGridAndScrollToTheSelection() async {
        let library = await makeLoadedLibrary(usage: store)
        let (model, _) = openPicker(on: library)

        #expect(model.handleIntent(.moveSelection(1)))
        #expect(model.selectedEmoji?.character == "🙂")
        #expect(model.scrollRequest?.target == .row("Smileys & Emotion-1"))

        #expect(model.handleIntent(.moveSelectionSideways(1)))
        #expect(model.selectedEmoji?.character == "🙃")
        _ = model.handleIntent(.moveSelectionSideways(1))
        #expect(model.selection == at(1, 0))
        #expect(model.scrollRequest?.target == .row("People & Body-0"))

        // The row above is 🙂 🙃, and its first column is 🙂.
        _ = model.handleIntent(.moveSelection(-1))
        #expect(model.selectedEmoji?.character == "🙂")
        _ = model.handleIntent(.moveSelection(-1))
        #expect(model.selection == at(0, 0))
        // The first row is under the first header, which has to show as well.
        #expect(model.scrollRequest?.target == .top)

        _ = model.handleIntent(.moveSelectionSideways(-1))
        #expect(model.selection == at(0, 0))
    }

    @Test func downFromTheEndOfARowLandsOnTheLastCellOfAShortRow() async {
        let library = await makeLoadedLibrary(usage: store)
        let (model, _) = openPicker(on: library)
        _ = model.handleIntent(.moveSelectionSideways(7))
        #expect(model.selectedEmoji?.character == "😂")

        _ = model.handleIntent(.moveSelection(1))

        #expect(model.selectedEmoji?.character == "🙃")
    }

    @Test func arrowsWithNothingToSelectAreTakenAndDoNothing() async {
        let library = await makeLoadedLibrary(usage: store)
        let picker = openPicker(on: library)
        await type("zzz", on: picker)

        #expect(picker.model.handleIntent(.moveSelection(1)))
        #expect(picker.model.handleIntent(.moveSelectionSideways(-1)))
        #expect(picker.model.selection == nil)
    }

    // MARK: A key right after typing

    // The letter has reached the field but not yet the screen: `searchText` is set and the
    // stream has not delivered it.

    @Test func arrowRightAfterTypingMovesInTheNewGrid() async {
        let library = await makeLoadedLibrary(usage: store)
        let picker = openPicker(on: library)

        picker.context.searchText = "fire"
        _ = picker.model.handleIntent(.moveSelectionSideways(1))

        #expect(characters(in: picker.model) == [["🔥", "🚒"]])
        #expect(picker.model.selectedEmoji?.character == "🚒")

        // The letter arrives, and the selection stays where the arrow put it.
        picker.context.type("fire")
        await settle()
        #expect(picker.model.selectedEmoji?.character == "🚒")
    }

    @Test func returnRightAfterTypingPastesWhatTheNewTextFinds() async throws {
        let library = await makeLoadedLibrary(usage: store)
        let picker = openPicker(on: library)

        picker.context.searchText = "thumbs"
        // The shell offers Return to the screen first, and runs the first action when the
        // screen leaves it.
        #expect(!picker.model.handleIntent(.performPrimary))
        let primary = try #require(picker.context.screenActions.first)
        let outcome = try await primary.perform(picker.context.fakeActionContext)

        #expect(outcome == .closeLauncher)
        #expect(picker.context.fakeActionContext.pasted == [.text("👍", cursorOffsetFromEnd: nil)])
    }

    @Test func shortcutRightAfterTypingCopiesWhatTheNewTextFinds() async throws {
        let library = await makeLoadedLibrary(usage: store)
        let picker = openPicker(on: library)

        picker.context.searchText = "fire engine"
        _ = try await perform("Copy Emoji", on: picker.context)

        #expect(picker.context.fakeActionContext.copied == [.text("🚒", cursorOffsetFromEnd: nil)])
    }

    @Test func actionRightAfterTextThatFindsNothingDoesNothing() async throws {
        let library = await makeLoadedLibrary(usage: store)
        let picker = openPicker(on: library)
        let paste = try #require(picker.context.screenActions.first)

        picker.context.searchText = "zzz"
        let outcome = try await paste.perform(picker.context.fakeActionContext)

        #expect(outcome == .keepOpen)
        #expect(picker.context.fakeActionContext.pasted.isEmpty)
        #expect(frecency(of: "😀", in: library) == 0)
        #expect(titles(of: picker.context).isEmpty)
    }

    // MARK: Actions

    @Test func actionsAreListedOnceWhileSomethingIsFound() async {
        let library = await makeLoadedLibrary(usage: store)
        let picker = openPicker(on: library)

        await type("fire", on: picker)
        await type("thumbs", on: picker)
        _ = picker.model.handleIntent(.moveSelection(1))

        #expect(picker.context.screenActionsSetCount == 1)
        #expect(titles(of: picker.context) == allActionTitles)
        // Return pastes, ⌘↩ copies.
        let actions = picker.context.screenActions
        #expect(ActionShortcuts.shortcut(ofActionAt: 0, in: actions) == nil)
        #expect(
            ActionShortcuts.shortcut(ofActionAt: 1, in: actions) == ActionShortcuts.secondAction)
    }

    @Test func pasteAndCopyUseTheSkinTone() async throws {
        let library = await makeLoadedLibrary(usage: store)
        let picker = openPicker(on: library, skinTone: .medium)
        let actionContext = picker.context.fakeActionContext
        await type("thumbs", on: picker)

        #expect(try await perform("Paste Emoji", on: picker.context) == .closeLauncher)
        #expect(try await perform("Copy Emoji", on: picker.context) == .copiedToClipboard)

        #expect(actionContext.pasted == [.text("👍🏽", cursorOffsetFromEnd: nil)])
        #expect(actionContext.copied == [.text("👍🏽", cursorOffsetFromEnd: nil)])
    }

    @Test func emojiWithoutTonesIsPastedAsItIsInEveryTone() async throws {
        let library = await makeLoadedLibrary(usage: store)
        let picker = openPicker(on: library, skinTone: .dark)
        await type("fire", on: picker)

        _ = try await perform("Paste Emoji", on: picker.context)

        #expect(picker.context.fakeActionContext.pasted == [.text("🔥", cursorOffsetFromEnd: nil)])
    }

    @Test func pasteAndCopyCountAPickOfTheEmojiWithoutItsToneAndTheTypedText() async throws {
        let library = await makeLoadedLibrary(usage: store)
        let picker = openPicker(on: library, skinTone: .dark)
        await type("Thumbs", on: picker)

        _ = try await perform("Paste Emoji", on: picker.context)
        #expect(frecency(of: "👍", in: library) == 1)
        _ = try await perform("Copy Emoji", on: picker.context)
        #expect(frecency(of: "👍", in: library) == 2)

        #expect(frecency(of: "👍🏿", in: library) == 0)
        #expect(library.usage.affinity(of: .emoji("👍"), query: "thumbs", at: now) == 2)
    }

    @Test func copyNameAndCopyCodePointsCountNoPick() async throws {
        let library = await makeLoadedLibrary(usage: store)
        let picker = openPicker(on: library, skinTone: .medium)
        let actionContext = picker.context.fakeActionContext
        await type("thumbs", on: picker)

        #expect(try await perform("Copy Emoji Name", on: picker.context) == .copiedToClipboard)
        #expect(try await perform("Copy Code Points", on: picker.context) == .copiedToClipboard)

        // The code points of the emoji as it would be pasted, in the tone.
        #expect(
            actionContext.copied == [
                .text("thumbs up", cursorOffsetFromEnd: nil),
                .text("U+1F44D U+1F3FD", cursorOffsetFromEnd: nil),
            ])
        #expect(frecency(of: "👍", in: library) == 0)
    }

    @Test func changeSkinToneClosesTheLauncherAndOpensSettings() async throws {
        let library = await makeLoadedLibrary(usage: store)
        let picker = openPicker(on: library)

        let outcome = try await perform("Change Skin Tone…", on: picker.context)

        #expect(outcome == .closeLauncher)
        #expect(picker.context.fakeActionContext.calls == [.closeLauncher])
        #expect(settings.openCount == 1)
    }

    // MARK: The mouse

    @Test func clickSelectsWithoutScrolling() async {
        let library = await makeLoadedLibrary(usage: store)
        let (model, _) = openPicker(on: library)
        let scrollBefore = model.scrollRequest

        model.select(at(1, 1))

        #expect(model.selectedEmoji?.character == "👍")
        #expect(model.scrollRequest == scrollBefore)
    }

    @Test func doubleClickPastesTheEmojiInTheSkinToneAndCountsAPick() async {
        let library = await makeLoadedLibrary(usage: store)
        let (model, context) = openPicker(on: library, skinTone: .light)

        model.paste(at: at(1, 0))
        while context.fakeActionContext.pasted.isEmpty {
            await Task.yield()
        }

        #expect(model.selection == at(1, 0))
        #expect(context.fakeActionContext.pasted == [.text("👋🏻", cursorOffsetFromEnd: nil)])
        #expect(frecency(of: "👋", in: library) == 1)
    }

    // MARK: Loading

    @Test func catalogArrivingLateIsFilteredForWhatWasTypedMeanwhile() async {
        let (gate, opening) = AsyncStream.makeStream(of: Void.self)
        let library = EmojiLibrary(usage: store) {
            for await _ in gate {}
            return try EmojiCatalog(tsv: pickerTestFile)
        }
        library.startLoading()
        let picker = openPicker(on: library)

        // Empty, and without a message, for the moment the load takes.
        #expect(picker.model.grid.rows.isEmpty)
        #expect(picker.model.selection == nil)
        #expect(picker.model.message == nil)
        #expect(titles(of: picker.context).isEmpty)

        picker.context.type("fire")
        await settle()
        opening.finish()
        await waitUntil { picker.model.selection != nil }

        #expect(characters(in: picker.model) == [["🔥", "🚒"]])
        #expect(titles(of: picker.context) == allActionTitles)
    }

    @Test func failedLoadSaysSo() async {
        let library = EmojiLibrary(usage: store) {
            throw EmojiLoadFailure()
        }
        _ = await library.catalogWhenLoaded()

        let picker = openPicker(on: library)

        #expect(picker.model.message == "Couldn't load the emoji")
        #expect(picker.model.grid.rows.isEmpty)
        #expect(titles(of: picker.context).isEmpty)
        picker.context.type("fire")
        await settle()
        #expect(picker.model.grid.rows.isEmpty)
        #expect(picker.model.message == "Couldn't load the emoji")
    }

    @Test func loadFailingWhileThePickerIsOpenSaysSo() async {
        let (gate, opening) = AsyncStream.makeStream(of: Void.self)
        let library = EmojiLibrary(usage: store) {
            for await _ in gate {}
            throw EmojiLoadFailure()
        }
        let picker = openPicker(on: library)
        #expect(picker.model.message == nil)

        opening.finish()
        await waitUntil { picker.model.message != nil }

        #expect(picker.model.message == "Couldn't load the emoji")
        #expect(titles(of: picker.context).isEmpty)
    }

    // MARK: Leaving

    @Test(arguments: [LauncherIntent.escape, .back])
    func leavingClosesTheLauncherWhenTheHotkeyOpenedThePicker(_ intent: LauncherIntent) async {
        let library = await makeLoadedLibrary(usage: store)
        let picker = openPicker(on: library, openedByHotKey: true)

        #expect(picker.model.handleIntent(intent))
        #expect(picker.context.fakeActionContext.closeLauncherCount == 1)
    }

    @Test(arguments: [LauncherIntent.escape, .back])
    func leavingIsLeftToTheShellWhenTheLauncherOpenedThePicker(_ intent: LauncherIntent) async {
        let library = await makeLoadedLibrary(usage: store)
        let picker = openPicker(on: library, openedByHotKey: false)

        #expect(!picker.model.handleIntent(intent))
        #expect(picker.context.fakeActionContext.closeLauncherCount == 0)
    }

    @Test(arguments: [LauncherIntent.performPrimary, .tabComplete, .activateIndex(1)])
    func otherKeysAreLeftToTheShell(_ intent: LauncherIntent) async {
        let library = await makeLoadedLibrary(usage: store)
        let (model, _) = openPicker(on: library)

        #expect(!model.handleIntent(intent))
        #expect(model.selection == at(0, 0))
    }
}
