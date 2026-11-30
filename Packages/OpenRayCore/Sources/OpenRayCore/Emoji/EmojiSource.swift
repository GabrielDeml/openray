import Foundation

/// The emoji picker in root search (docs/DESIGN.md §4.12): the one command, "Search Emoji",
/// that opens it. The emoji themselves are not in root search; the picker searches them.
public struct EmojiSource: SearchSource {
    public static let feature = FeatureID(rawValue: "emoji")
    /// The picker, the feature's one screen.
    public static let pickerScreen = "picker"
    /// The argument of the request when the command's own hotkey opened the picker.
    static let openedByHotKeyArgument = "hotkey"

    /// The request that opens the picker.
    ///
    /// - Parameter openedByHotKey: Whether the command's hotkey opens it, and not the
    ///   launcher. Leaving the picker then closes the launcher instead of showing root search.
    public static func pickerScreenRequest(openedByHotKey: Bool) -> ScreenRequest {
        var argument: String?
        if openedByHotKey {
            argument = openedByHotKeyArgument
        }
        return ScreenRequest(feature: feature, screen: pickerScreen, argument: argument)
    }

    public let id = SourceID(rawValue: "emoji")
    public let latency = SourceLatency.inline

    public init() {}

    /// The "Search Emoji" command, which never changes. Being indexed is what lets the user
    /// find it by name, give it an alias or a hotkey, or turn it off in Settings.
    public func indexedItems() -> AsyncStream<[SearchItem]> {
        let command = Self.searchCommand()
        return AsyncStream { continuation in
            continuation.yield([command])
            continuation.finish()
        }
    }

    private static func searchCommand() -> SearchItem {
        let title = String(
            localized: "Search Emoji", bundle: .module,
            comment: "The command that opens the emoji picker.")
        let keywords = [
            String(
                localized: "Emoji Picker", bundle: .module,
                comment: "Another name the Search Emoji command is found by."),
            String(
                localized: "Emoticons", bundle: .module,
                comment: "Another word the Search Emoji command is found by."),
            String(
                localized: "Smileys", bundle: .module,
                comment: "Another word the Search Emoji command is found by."),
        ]
        var alternateNames: [NameVariant] = []
        for keyword in keywords {
            alternateNames.append(.keyword(keyword))
        }
        let kindLabel = String(
            localized: "Command", bundle: .module,
            comment: "The kind of a search result that is a command, shown at the end of its row."
        )

        let open = ActionDescriptor(id: ActionID(rawValue: "search"), title: title) { context in
            .push(pickerScreenRequest(openedByHotKey: context.startedByHotKey))
        }
        // Tab opens the picker from the launcher, never from a hotkey.
        let tabTarget = pickerScreenRequest(openedByHotKey: false)
        return SearchItem(
            id: .command(feature, "search"), title: title, alternateNames: alternateNames,
            icon: .symbol("face.smiling"), kindLabel: kindLabel, tabTarget: tabTarget,
            actions: [open])
    }
}
