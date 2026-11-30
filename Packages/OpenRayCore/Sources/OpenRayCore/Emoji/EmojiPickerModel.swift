import Foundation
import Observation

/// The emoji picker's screen (docs/DESIGN.md §4.12): the grid for what is in the search field,
/// the selection the arrow keys move, and the actions that paste or copy the selected emoji.
///
/// The feature makes one each time the screen is pushed. Everything slow has been done at
/// launch by the `EmojiLibrary`, so building one only lays out the grid.
@MainActor @Observable public final class EmojiPickerModel {
    /// Asks the view to scroll. `serial` makes two requests for the same place distinct.
    public struct ScrollRequest: Equatable, Sendable {
        public enum Target: Equatable, Sendable {
            /// Above everything, so that the first header shows.
            case top
            /// The row with this ID, as little as it takes to show it.
            case row(String)
        }

        public let target: Target
        public let serial: UInt64
    }

    /// How many emoji a row of the grid has.
    public static let columns = 8
    /// Two rows of "Frequently Used".
    public static let frequentlyUsedLimit = 16

    public private(set) var grid: EmojiGrid
    /// nil while the grid is empty: nothing is found, or the emoji are not loaded yet.
    public private(set) var selection: EmojiGrid.Position?
    public private(set) var scrollRequest: ScrollRequest?
    /// What the screen says in place of an empty grid: that nothing was found, or that the
    /// emoji could not be loaded. nil while they are still loading, which takes a moment at
    /// most and only right after launch.
    public private(set) var message: String?
    /// The tone the grid shows and Paste and Copy use, for every emoji that has tones.
    public let skinTone: EmojiSkinTone

    @ObservationIgnored private let library: EmojiLibrary
    @ObservationIgnored private weak var context: (any ScreenContext)?
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let openSettings: @MainActor () -> Void
    /// Whether the command's own hotkey opened the screen. Leaving it then closes the
    /// launcher: the root search under it was never what the user asked for.
    @ObservationIgnored private let openedByHotKey: Bool
    /// nil until the library has its catalog.
    @ObservationIgnored private var catalog: EmojiCatalog?
    /// The search text the grid was made for. nil while there is no grid yet.
    @ObservationIgnored private var gridText: String?
    /// The emoji of "Frequently Used", decided when the grid is first made for the empty field
    /// and kept for as long as the screen is open. nil until then.
    @ObservationIgnored private var frequentlyUsed: [Emoji]?
    /// Whether the screen has its actions now. It has them while an emoji is selected.
    @ObservationIgnored private var listsActions = false
    @ObservationIgnored private var followingText: Task<Void, Never>?
    @ObservationIgnored private var waitingForCatalog: Task<Void, Never>?

    /// - Parameters:
    ///   - context: The screen's context. Its request's argument says whether the command's
    ///     hotkey opened the screen (`EmojiSource.pickerScreenRequest(openedByHotKey:)`).
    ///   - openSettings: Opens the Emoji pane of the settings window.
    public init(
        library: EmojiLibrary, skinTone: EmojiSkinTone, context: any ScreenContext,
        now: @escaping () -> Date = { Date() }, openSettings: @escaping @MainActor () -> Void
    ) {
        self.library = library
        self.skinTone = skinTone
        self.context = context
        self.now = now
        self.openSettings = openSettings
        openedByHotKey = context.request.argument == EmojiSource.openedByHotKeyArgument
        grid = EmojiGrid(sections: [], columns: Self.columns)

        if let catalog = library.catalog {
            self.catalog = catalog
            syncToSearchText()
        } else if library.loadFailed {
            message = Self.loadFailedMessage
        } else {
            // Only right after launch. The grid stays empty, without a message, for the moment
            // this takes.
            waitingForCatalog = Task { [weak self, library] in
                let catalog = await library.catalogWhenLoaded()
                self?.catalogArrived(catalog)
            }
        }

        let textChanges = context.searchTextChanges()
        // The stream ends when the screen is popped, and the task with it.
        followingText = Task { [weak self] in
            for await _ in textChanges {
                self?.syncToSearchText()
            }
        }
    }

    deinit {
        followingText?.cancel()
        waitingForCatalog?.cancel()
    }

    public var selectedEmoji: Emoji? {
        guard let selection else { return nil }
        return grid.emoji(at: selection)
    }

    /// Whether the user is looking at the screen, for the view to know when to announce the
    /// selected emoji to VoiceOver.
    public var isOnScreen: Bool {
        context?.isOnScreen ?? false
    }

    // MARK: - Following the search field

    private func catalogArrived(_ catalog: EmojiCatalog?) {
        guard let catalog else {
            message = Self.loadFailedMessage
            return
        }
        self.catalog = catalog
        // Whatever the user typed while waiting.
        syncToSearchText()
    }

    /// Makes the grid for the text in the search field now, unless the grid is made for it
    /// already. The first emoji is then selected and the grid scrolled to the top.
    ///
    /// It reads the field and not the text the stream delivered. A typed letter reaches the
    /// screen through the stream one main-actor job after the key press, and a key pressed in
    /// between, such as ↓ or Return after "fire", has to act on what "fire" finds. So every
    /// key and every action calls this first, and the letter, when it arrives, changes
    /// nothing more.
    private func syncToSearchText() {
        guard let catalog, let context else { return }
        let text = context.searchText
        if text == gridText {
            return
        }
        gridText = text

        var sections: [EmojiGrid.Section] = []
        if SearchQuery(text).normalized.isEmpty {
            let frequentlyUsed = frequentlyUsedEmoji(in: catalog)
            sections.append(
                EmojiGrid.Section(
                    id: "frequently-used", title: Self.frequentlyUsedTitle,
                    emoji: frequentlyUsed))
            for group in catalog.groups {
                sections.append(
                    EmojiGrid.Section(id: group.name, title: group.name, emoji: group.emoji))
            }
        } else {
            let found = catalog.search(text, usage: library.usage, now: now())
            sections.append(EmojiGrid.Section(id: "matches", title: nil, emoji: found))
        }
        grid = EmojiGrid(sections: sections, columns: Self.columns)

        selection = grid.first
        if selection == nil {
            message = Self.noResultsMessage
        } else {
            message = nil
        }
        requestScroll(to: .top)
        listActions()
    }

    /// The emoji the user picked most, at most two rows of them. Picks of an emoji that this
    /// Mac cannot draw, or that a later Unicode took out, leave the section shorter.
    ///
    /// Decided once, so that the section does not change under the user during one open.
    private func frequentlyUsedEmoji(in catalog: EmojiCatalog) -> [Emoji] {
        if let frequentlyUsed {
            return frequentlyUsed
        }
        let mostUsed = library.usage.mostUsed(
            in: .emoji, limit: Self.frequentlyUsedLimit, at: now())
        var found: [Emoji] = []
        for id in mostUsed {
            if let emoji = catalog.emoji(withID: id) {
                found.append(emoji)
            }
        }
        frequentlyUsed = found
        return found
    }

    private func requestScroll(to target: ScrollRequest.Target) {
        let previousSerial = scrollRequest?.serial ?? 0
        scrollRequest = ScrollRequest(target: target, serial: previousSerial + 1)
    }

    // MARK: - Keys and the mouse

    /// Takes the arrows, which move through the grid, and Esc and Delete when the command's
    /// hotkey opened the screen. Return is not taken: it runs the screen's first action, Paste
    /// Emoji, as on every screen.
    public func handleIntent(_ intent: LauncherIntent) -> Bool {
        syncToSearchText()

        switch intent {
        case .moveSelection(let steps):
            if let selection {
                moveSelection(to: grid.moved(selection, vertically: steps))
            }
            return true

        case .moveSelectionSideways(let steps):
            if let selection {
                moveSelection(to: grid.moved(selection, sideways: steps))
            }
            return true

        case .escape, .back:
            // Leaving the screen would show the root search, which the user never asked for.
            // The launcher goes, and the app the user was in comes back.
            if !openedByHotKey {
                return false
            }
            context?.actionContext.closeLauncher()
            return true

        default:
            return false
        }
    }

    private func moveSelection(to position: EmojiGrid.Position) {
        selection = position
        // The first row is under the first header, which has to show as well.
        if grid.isInFirstRow(position) {
            requestScroll(to: .top)
        } else {
            requestScroll(to: .row(grid.rowID(of: position)))
        }
    }

    /// A click on a cell. The grid is not brought up to date first: the click was on the grid
    /// as it is drawn.
    public func select(_ position: EmojiGrid.Position) {
        if grid.emoji(at: position) == nil {
            return
        }
        selection = position
    }

    /// A double click on a cell: selects it and pastes its emoji, as Paste Emoji would.
    public func paste(at position: EmojiGrid.Position) {
        guard let emoji = grid.emoji(at: position), let context else { return }
        selection = position
        recordPick(of: emoji)

        let actionContext = context.actionContext
        let character = emoji.character(in: skinTone)
        Task {
            // The paste service hides the launcher itself, and says in the HUD when it could
            // only copy.
            _ = await actionContext.paste(.text(character, cursorOffsetFromEnd: nil))
        }
    }

    // MARK: - Actions

    /// Lists the actions while an emoji is selected, and none while nothing is. They read the
    /// selection when they run, so the list is set only when that changes.
    private func listActions() {
        let hasSelection = selection != nil
        if hasSelection == listsActions {
            return
        }
        listsActions = hasSelection

        if hasSelection {
            let actions = [
                pasteAction(), copyAction(), copyNameAction(), copyCodePointsAction(),
                changeSkinToneAction(),
            ]
            context?.setScreenActions(actions)
        } else {
            context?.setScreenActions([])
        }
    }

    /// The emoji an action is about: the one selected once the grid is up to date. A shortcut
    /// pressed right after a letter reaches the action before the letter reaches the screen.
    private func emojiToActOn() -> Emoji? {
        syncToSearchText()
        return selectedEmoji
    }

    /// Counted under the emoji without a tone, with the text it was found by.
    private func recordPick(of emoji: Emoji) {
        let query = context?.searchText ?? ""
        library.recordPick(of: emoji, query: query, at: now())
    }

    private func pasteAction() -> ActionDescriptor {
        let title = String(
            localized: "Paste Emoji", bundle: .module,
            comment: "The action that pastes the selected emoji into the app the user was in.")

        return ActionDescriptor(id: ActionID(rawValue: "paste"), title: title) {
            [weak self] actionContext in
            guard let self, let emoji = self.emojiToActOn() else { return .keepOpen }
            self.recordPick(of: emoji)
            let character = emoji.character(in: self.skinTone)
            // The result is not looked at: the paste service itself tells the user when it
            // could only copy.
            _ = await actionContext.paste(.text(character, cursorOffsetFromEnd: nil))
            return .closeLauncher
        }
    }

    /// The second action, so ⌘↩ runs it (`ActionShortcuts`).
    private func copyAction() -> ActionDescriptor {
        let title = String(
            localized: "Copy Emoji", bundle: .module,
            comment: "The action that copies the selected emoji to the clipboard.")

        return ActionDescriptor(
            id: ActionID(rawValue: "copy"), title: title, icon: .symbol("doc.on.doc")
        ) { [weak self] actionContext in
            guard let self, let emoji = self.emojiToActOn() else { return .keepOpen }
            self.recordPick(of: emoji)
            let character = emoji.character(in: self.skinTone)
            actionContext.copy(.text(character, cursorOffsetFromEnd: nil))
            return .copiedToClipboard
        }
    }

    /// Not a pick: the name is not the emoji.
    private func copyNameAction() -> ActionDescriptor {
        let title = String(
            localized: "Copy Emoji Name", bundle: .module,
            comment:
                "The action that copies the name of the selected emoji, such as “thumbs up”, to the clipboard."
        )

        return ActionDescriptor(id: ActionID(rawValue: "copy-name"), title: title) {
            [weak self] actionContext in
            guard let self, let emoji = self.emojiToActOn() else { return .keepOpen }
            actionContext.copy(.text(emoji.name, cursorOffsetFromEnd: nil))
            return .copiedToClipboard
        }
    }

    /// The code points of the emoji as it would be pasted, in the user's skin tone.
    private func copyCodePointsAction() -> ActionDescriptor {
        let title = String(
            localized: "Copy Code Points", bundle: .module,
            comment:
                "The action that copies the Unicode code points of the selected emoji, such as “U+1F44D U+1F3FD”, to the clipboard."
        )

        return ActionDescriptor(id: ActionID(rawValue: "copy-code-points"), title: title) {
            [weak self] actionContext in
            guard let self, let emoji = self.emojiToActOn() else { return .keepOpen }
            let codePoints = Emoji.codePoints(of: emoji.character(in: self.skinTone))
            actionContext.copy(.text(codePoints, cursorOffsetFromEnd: nil))
            return .copiedToClipboard
        }
    }

    private func changeSkinToneAction() -> ActionDescriptor {
        let title = String(
            localized: "Change Skin Tone…", bundle: .module,
            comment:
                "The action in the emoji picker that opens the settings where the skin tone of emoji is chosen."
        )
        let openSettings = openSettings

        return ActionDescriptor(id: ActionID(rawValue: "change-skin-tone"), title: title) {
            actionContext in
            // Settings is a window outside the panel.
            actionContext.closeLauncher()
            openSettings()
            return .closeLauncher
        }
    }

    // MARK: - Wording

    private static var frequentlyUsedTitle: String {
        String(
            localized: "Frequently Used", bundle: .module,
            comment: "The header of the emoji the user picked most, at the top of the emoji picker."
        )
    }

    private static var noResultsMessage: String {
        String(
            localized: "No Results", bundle: .module,
            comment:
                "Shown in the emoji picker when no emoji has what is typed in its name or keywords."
        )
    }

    private static var loadFailedMessage: String {
        String(
            localized: "Couldn't load the emoji", bundle: .module,
            comment:
                "Shown in the emoji picker in place of the emoji when OpenRay could not read its list of emoji."
        )
    }
}
