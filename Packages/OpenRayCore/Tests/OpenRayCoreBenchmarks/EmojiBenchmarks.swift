import Foundation
import Testing

import OpenRayCore

extension Benchmarks {
    /// What a keystroke costs in the emoji picker: one query searched over every emoji that
    /// ships (docs/DESIGN.md §4.12). The search runs on the main actor, synchronously, which
    /// is only right while it stays far below the 1 ms above which DESIGN §3.4 asks for
    /// `@concurrent`.
    @Suite struct EmojiBenchmarks {
        private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

        /// Picks of every twentieth emoji, some of them with a query, so that frecency and
        /// query affinity have something to add for some matches, as in real use.
        private func sampleUsage(of catalog: EmojiCatalog) -> UsageSnapshot {
            var usage = UsageSnapshot()
            var index = 0
            for group in catalog.groups {
                for emoji in group.emoji {
                    if index.isMultiple(of: 20) {
                        usage.record(pick: emoji.id, query: "s", at: now)
                    }
                    index += 1
                }
            }
            return usage
        }

        @Test func queriesAsTheyAreTyped() async throws {
            let catalog = try await EmojiCatalog.bundled { _ in true }
            let usage = sampleUsage(of: catalog)
            var emojiCount = 0
            for group in catalog.groups {
                emojiCount += group.emoji.count
            }
            let clock = ContinuousClock()

            // One letter is the worst case: it is found at the start of more words than any
            // longer query, and every match is ranked and sorted. The others are what is
            // typed most: a word, a word being typed, and two words.
            let queries = ["s", "sm", "smile", "heart", "red heart", "flag united", "zzz"]
            for query in queries {
                var samples = BenchmarkSamples()
                var matchCount = 0

                for run in 0..<(Benchmarks.warmUpRuns + Benchmarks.measuredRuns) {
                    let start = clock.now
                    let found = catalog.search(query, usage: usage, now: now)
                    let elapsed = clock.now - start

                    matchCount = found.count
                    if run >= Benchmarks.warmUpRuns {
                        samples.add(elapsed)
                    }
                }

                // "zzz" finds only the four sleepy emoji, 💤 and those with the keyword, so it
                // measures little but the scan. It is not counted on to find anything.
                if query != "zzz" {
                    #expect(matchCount > 0)
                }
                samples.report(
                    "emoji search \"\(query)\" over \(emojiCount) emoji, \(matchCount) matches")
            }
        }

        /// What the feature does once at launch, off the main actor: reading the file,
        /// folding every name and keyword, and doing it again for what the Mac can draw.
        @Test func loadingTheBundledCatalog() async throws {
            var samples = BenchmarkSamples()
            let clock = ContinuousClock()
            var groupCount = 0

            // Fewer runs than the others: each takes milliseconds, and it happens once a
            // launch.
            for run in 0..<(Benchmarks.warmUpRuns + 50) {
                let start = clock.now
                let catalog = try await EmojiCatalog.bundled { _ in true }
                let elapsed = clock.now - start

                groupCount = catalog.groups.count
                if run >= Benchmarks.warmUpRuns {
                    samples.add(elapsed)
                }
            }

            #expect(groupCount > 0)
            samples.report("loading the bundled emoji catalog")
        }
    }
}
