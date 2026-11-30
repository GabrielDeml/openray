import AppKit
import OpenRayCore
import SwiftUI

/// The emoji picker (docs/DESIGN.md §4.12): "Search Emoji" in search, the grid it opens, and
/// the pane of Settings where the skin tone is chosen.
final class EmojiFeature: Feature {
    let id = EmojiSource.feature

    /// The catalog, its search index and the usage the picker ranks with. Made and loaded at
    /// launch and kept while the app runs, so that opening the picker loads nothing.
    private var library: EmojiLibrary?

    func makeSources(_ env: FeatureEnvironment) -> [any SearchSource] {
        let library = EmojiLibrary(usage: env.usage) {
            try await EmojiCatalog.bundled(canDraw: EmojiGlyphs.canDraw)
        }
        library.startLoading()
        self.library = library

        let skinTone = env.preferences.emojiSkinTone
        Task {
            await Self.drawFirstEmoji(of: library, skinTone: skinTone)
        }
        return [EmojiSource()]
    }

    func settingsPane(_ env: FeatureEnvironment) -> SettingsPane? {
        SettingsPane(
            id: SettingsPane.emojiID, title: "Emoji", systemImage: "face.smiling", order: 75,
            makeView: { AnyView(EmojiSettingsView(preferences: env.preferences)) })
    }

    func makeScreen(
        _ request: ScreenRequest, context: any ScreenContext, env: FeatureEnvironment
    ) -> ScreenSpec? {
        guard request.screen == EmojiSource.pickerScreen, let library else { return nil }

        let showSettings = env.showSettings
        let model = EmojiPickerModel(
            library: library, skinTone: env.preferences.emojiSkinTone, context: context
        ) {
            showSettings(SettingsPane.emojiID)
        }
        return ScreenSpec(
            title: String(localized: "Search Emoji"),
            searchBar: .filter(placeholder: String(localized: "Search emoji…")),
            body: .custom(AnyView(EmojiGridView(model: model)), handleIntent: model.handleIntent),
            takesSidewaysArrows: true)
    }

    /// Draws what the picker's first frame shows once, off the main actor, as soon as the
    /// catalog is loaded: the first drawing of a colour emoji is the slow one.
    ///
    /// That is "Frequently Used" and the first five rows of the first group, which is more than
    /// fits under it. A skin tone chosen later, or a Frequently Used that changed, is drawn the
    /// first time the picker shows it.
    private static func drawFirstEmoji(of library: EmojiLibrary, skinTone: EmojiSkinTone) async {
        guard let catalog = await library.catalogWhenLoaded() else { return }

        var characters: [String] = []
        let mostUsed = library.usage.mostUsed(
            in: .emoji, limit: EmojiPickerModel.frequentlyUsedLimit, at: Date())
        for id in mostUsed {
            if let emoji = catalog.emoji(withID: id) {
                characters.append(emoji.character(in: skinTone))
            }
        }
        if let firstGroup = catalog.groups.first {
            for emoji in firstGroup.emoji.prefix(5 * EmojiPickerModel.columns) {
                characters.append(emoji.character(in: skinTone))
            }
        }

        // The panel opens on the screen under the mouse, which may have another scale. That
        // screen's first frame is then as slow as without this.
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        await EmojiGlyphs.warm(characters, pointSize: EmojiGridView.glyphSize, scale: scale)
    }
}
