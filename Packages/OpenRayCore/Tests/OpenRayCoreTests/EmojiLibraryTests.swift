import Foundation
import Synchronization
import Testing

import OpenRayCore

/// Counts how often the library read the catalog. The load runs off the main actor.
private final class LoadCounter: Sendable {
    private let count = Mutex(0)

    var value: Int {
        count.withLock { $0 }
    }

    func countOne() {
        count.withLock { $0 += 1 }
    }
}

@MainActor @Suite(.timeLimit(.minutes(1))) struct EmojiLibraryTests {
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private let store = InMemoryUsageStore()

    private func makeLibrary(counting loads: LoadCounter = LoadCounter()) -> EmojiLibrary {
        EmojiLibrary(usage: store) {
            loads.countOne()
            return try EmojiCatalog(tsv: pickerTestFile)
        }
    }

    /// Waits for the store to have the pick, which the library writes from a task of its own.
    private func waitForStoredPick(of id: ItemID) async {
        while await store.snapshot().frecency(of: id, at: now) == 0 {
            await Task.yield()
        }
    }

    @Test func nothingIsReadBeforeLoadingStarts() {
        let loads = LoadCounter()
        let library = makeLibrary(counting: loads)

        #expect(library.catalog == nil)
        #expect(!library.loadFailed)
        #expect(library.usage.frecency(of: .emoji("🔥"), at: now) == 0)
        #expect(loads.value == 0)
    }

    @Test func loadingReadsTheCatalogAndTheUsage() async {
        await store.record(pick: .emoji("🔥"), query: "fire", at: now)
        let library = makeLibrary()

        library.startLoading()
        let catalog = await library.catalogWhenLoaded()

        #expect(
            catalog?.groups.map(\.name) == [
                "Smileys & Emotion", "People & Body", "Travel & Places",
            ])
        #expect(library.catalog?.groups == catalog?.groups)
        #expect(!library.loadFailed)
        #expect(library.usage.frecency(of: .emoji("🔥"), at: now) == 1)
    }

    @Test func catalogIsReadOnceHoweverOftenItIsAskedFor() async {
        let loads = LoadCounter()
        let library = makeLibrary(counting: loads)

        library.startLoading()
        library.startLoading()
        _ = await library.catalogWhenLoaded()
        _ = await library.catalogWhenLoaded()
        library.startLoading()

        #expect(loads.value == 1)
    }

    @Test func waitingForTheCatalogStartsTheLoading() async {
        let loads = LoadCounter()
        let library = makeLibrary(counting: loads)

        let catalog = await library.catalogWhenLoaded()

        #expect(catalog != nil)
        #expect(loads.value == 1)
    }

    @Test func failedLoadLeavesNoCatalogForGood() async {
        await store.record(pick: .emoji("🔥"), query: "", at: now)
        let library = EmojiLibrary(usage: store) {
            throw EmojiLoadFailure()
        }

        let catalog = await library.catalogWhenLoaded()

        #expect(catalog == nil)
        #expect(library.catalog == nil)
        #expect(library.loadFailed)
        // The usage is read all the same.
        #expect(library.usage.frecency(of: .emoji("🔥"), at: now) == 1)
        #expect(await library.catalogWhenLoaded() == nil)
    }

    @Test func pickCountsInTheCopyAtOnceAndReachesTheStore() async throws {
        let library = await makeLoadedLibrary(usage: store)
        let fire = try #require(library.catalog?.emoji(withID: .emoji("🔥")))

        library.recordPick(of: fire, query: "Fire", at: now)

        // Before the store has it: the next open of the picker reads the copy.
        #expect(library.usage.frecency(of: .emoji("🔥"), at: now) == 1)
        #expect(library.usage.affinity(of: .emoji("🔥"), query: "fire", at: now) == 1)
        await waitForStoredPick(of: .emoji("🔥"))
        let stored = await store.snapshot()
        #expect(stored.affinity(of: .emoji("🔥"), query: "fire", at: now) == 1)
    }

    @Test func pickIsCountedUnderTheEmojiWithoutATone() async throws {
        let library = await makeLoadedLibrary(usage: store)
        let thumbsUp = try #require(library.catalog?.emoji(withID: .emoji("👍")))

        library.recordPick(of: thumbsUp, query: "", at: now)

        #expect(library.usage.frecency(of: .emoji("👍"), at: now) == 1)
        #expect(library.usage.frecency(of: .emoji("👍🏽"), at: now) == 0)
        await waitForStoredPick(of: .emoji("👍"))
    }
}
