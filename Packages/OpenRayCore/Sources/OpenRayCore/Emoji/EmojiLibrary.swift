import Foundation

/// What the emoji picker needs before it opens (docs/DESIGN.md §4.12): the catalog with its
/// search index, and a copy of the usage to rank with. The feature makes one at launch and
/// keeps it while OpenRay runs, so that opening the picker loads nothing.
///
/// Why a copy of the usage: `UsageStore.snapshot()` is `async` on an actor, and the picker's
/// model is built synchronously between the key press and the first frame. Without the copy,
/// "Frequently Used" would arrive a frame late and push the grid down under the user. Only the
/// picker records the picks of emoji, so the copy cannot drift from the store.
@MainActor public final class EmojiLibrary {
    /// nil until the catalog is loaded, and for good when loading it failed.
    public private(set) var catalog: EmojiCatalog?
    /// Whether loading is over and found no catalog. The catalog itself has logged why.
    public private(set) var loadFailed = false
    /// The usage the picker ranks with: the store's as of launch, and every pick made since.
    public private(set) var usage = UsageSnapshot()

    private let usageStore: any UsageStore
    private let load: @Sendable () async throws -> EmojiCatalog
    private var loading: Task<Void, Never>?

    /// - Parameter load: Reads the catalog, which `EmojiCatalog.bundled(canDraw:)` does off the
    ///   main actor.
    public init(
        usage: any UsageStore, load: @escaping @Sendable () async throws -> EmojiCatalog
    ) {
        self.usageStore = usage
        self.load = load
    }

    /// Loads the catalog and the usage, both at once. Only the first call does anything.
    public func startLoading() {
        if loading != nil {
            return
        }
        let usageStore = usageStore
        let load = load
        loading = Task { [weak self] in
            async let loadedUsage = usageStore.snapshot()
            // A failure is not logged here: `EmojiCatalog.bundled(canDraw:)` has logged it,
            // with the line that is wrong.
            let loadedCatalog = try? await load()
            let usage = await loadedUsage

            guard let self else { return }
            self.usage = usage
            self.catalog = loadedCatalog
            self.loadFailed = loadedCatalog == nil
        }
    }

    /// The catalog once loading is over, or nil when it failed. Starts the loading if nothing
    /// has yet.
    public func catalogWhenLoaded() async -> EmojiCatalog? {
        startLoading()
        await loading?.value
        return catalog
    }

    /// Counts a pick of the emoji in the copy at once, so that the next open of the picker
    /// shows it, and writes it to the store.
    ///
    /// - Parameter query: The search field's text, as typed. Usage is counted under the emoji
    ///   without a tone, whichever tone was pasted.
    public func recordPick(of emoji: Emoji, query: String, at time: Date) {
        usage.record(pick: emoji.id, query: query, at: time)

        let usageStore = usageStore
        Task {
            do {
                try await usageStore.record(pick: emoji.id, query: query, at: time)
            } catch {
                // Only the write to the database failed. The copy here and the store's own
                // memory have counted the pick, so it counts until the app quits.
                Log.storage.error("Could not store a pick: \(error)")
            }
        }
    }
}
