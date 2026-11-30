import Testing

import OpenRayCore

/// `count` stand-ins for emoji, "a0", "a1" and on for the prefix "a". The grid only counts
/// them.
private func emoji(_ count: Int, _ prefix: String) -> [Emoji] {
    var emoji: [Emoji] = []
    for index in 0..<count {
        emoji.append(
            Emoji(character: "\(prefix)\(index)", name: "\(prefix) \(index)", keywords: []))
    }
    return emoji
}

private func at(_ section: Int, _ index: Int) -> EmojiGrid.Position {
    EmojiGrid.Position(section: section, index: index)
}

/// Three columns, and three sections whose last rows are short in different ways:
///
///     A    a0 a1 a2        section 0
///          a3 a4
///     B    b0 b1 b2        section 1
///          b3 b4 b5
///          b6
///     C    c0 c1           section 2
private let grid = EmojiGrid(
    sections: [
        EmojiGrid.Section(id: "a", title: "A", emoji: emoji(5, "a")),
        EmojiGrid.Section(id: "b", title: "B", emoji: emoji(7, "b")),
        EmojiGrid.Section(id: "c", title: "C", emoji: emoji(2, "c")),
    ], columns: 3)

@Suite struct EmojiGridTests {
    // MARK: Rows

    @Test func everySectionHasItsHeaderAndThenItsRowsOfCells() {
        #expect(
            grid.rows == [
                .header(id: "a-header", title: "A"),
                .cells(id: "a-0", section: 0, indices: 0..<3),
                .cells(id: "a-1", section: 0, indices: 3..<5),
                .header(id: "b-header", title: "B"),
                .cells(id: "b-0", section: 1, indices: 0..<3),
                .cells(id: "b-1", section: 1, indices: 3..<6),
                .cells(id: "b-2", section: 1, indices: 6..<7),
                .header(id: "c-header", title: "C"),
                .cells(id: "c-0", section: 2, indices: 0..<2),
            ])
    }

    @Test func sectionWithoutEmojiIsLeftOutHeaderAndAll() {
        let grid = EmojiGrid(
            sections: [
                EmojiGrid.Section(id: "frequent", title: "Frequently Used", emoji: []),
                EmojiGrid.Section(id: "a", title: "A", emoji: emoji(2, "a")),
            ], columns: 3)

        #expect(grid.sections.map(\.id) == ["a"])
        #expect(
            grid.rows == [
                .header(id: "a-header", title: "A"), .cells(id: "a-0", section: 0, indices: 0..<2),
            ])
        #expect(grid.first == at(0, 0))
    }

    @Test func sectionWithoutATitleHasNoHeader() {
        let grid = EmojiGrid(
            sections: [EmojiGrid.Section(id: "matches", title: nil, emoji: emoji(4, "m"))],
            columns: 3)

        #expect(
            grid.rows == [
                .cells(id: "matches-0", section: 0, indices: 0..<3),
                .cells(id: "matches-1", section: 0, indices: 3..<4),
            ])
    }

    @Test func emptyGridHasNoRowsAndNothingToSelect() {
        let empty = EmojiGrid(sections: [], columns: 8)

        #expect(empty.rows.isEmpty)
        #expect(empty.first == nil)
        #expect(empty.emoji(at: at(0, 0)) == nil)
    }

    @Test func emojiIsFoundByItsSectionAndItsIndexInTheSection() {
        #expect(grid.first == at(0, 0))
        #expect(grid.emoji(at: at(0, 0))?.character == "a0")
        #expect(grid.emoji(at: at(1, 6))?.character == "b6")
        #expect(grid.emoji(at: at(2, 1))?.character == "c1")
        #expect(grid.emoji(at: at(0, 5)) == nil)
        #expect(grid.emoji(at: at(3, 0)) == nil)
    }

    @Test func rowOfAPositionIsTheRowOfCellsItIsIn() {
        #expect(grid.rowID(of: at(0, 0)) == "a-0")
        #expect(grid.rowID(of: at(0, 4)) == "a-1")
        #expect(grid.rowID(of: at(1, 5)) == "b-1")
        #expect(grid.rowID(of: at(1, 6)) == "b-2")
        #expect(grid.rowID(of: at(2, 1)) == "c-0")
    }

    @Test func onlyTheFirstRowOfTheFirstSectionIsTheFirstRow() {
        #expect(grid.isInFirstRow(at(0, 0)))
        #expect(grid.isInFirstRow(at(0, 2)))
        #expect(!grid.isInFirstRow(at(0, 3)))
        #expect(!grid.isInFirstRow(at(1, 0)))
    }

    // MARK: Sideways

    @Test func sidewaysMovesWithinARow() {
        #expect(grid.moved(at(0, 0), sideways: 1) == at(0, 1))
        #expect(grid.moved(at(0, 2), sideways: -1) == at(0, 1))
        #expect(grid.moved(at(1, 4), sideways: 1) == at(1, 5))
    }

    @Test func sidewaysGoesFromTheEndOfARowToTheStartOfTheNextAndBack() {
        #expect(grid.moved(at(0, 2), sideways: 1) == at(0, 3))
        #expect(grid.moved(at(0, 3), sideways: -1) == at(0, 2))
        #expect(grid.moved(at(1, 5), sideways: 1) == at(1, 6))
    }

    @Test func sidewaysCrossesIntoTheNextAndThePreviousSection() {
        // From the end of a short last row to the first cell below the next header.
        #expect(grid.moved(at(0, 4), sideways: 1) == at(1, 0))
        #expect(grid.moved(at(1, 0), sideways: -1) == at(0, 4))
        #expect(grid.moved(at(1, 6), sideways: 1) == at(2, 0))
        #expect(grid.moved(at(2, 0), sideways: -1) == at(1, 6))
    }

    @Test func sidewaysStopsAtTheFirstAndTheLastCell() {
        #expect(grid.moved(at(0, 0), sideways: -1) == at(0, 0))
        #expect(grid.moved(at(2, 1), sideways: 1) == at(2, 1))
        #expect(grid.moved(at(0, 1), sideways: -5) == at(0, 0))
        #expect(grid.moved(at(1, 5), sideways: 50) == at(2, 1))
    }

    @Test func sidewaysByManyStepsCountsCellsInReadingOrder() {
        #expect(grid.moved(at(0, 1), sideways: 6) == at(1, 2))
        #expect(grid.moved(at(2, 1), sideways: -9) == at(0, 4))
    }

    // MARK: Up and down

    @Test func downAndUpKeepTheColumnBetweenFullRows() {
        #expect(grid.moved(at(1, 1), vertically: 1) == at(1, 4))
        #expect(grid.moved(at(1, 4), vertically: -1) == at(1, 1))
        #expect(grid.moved(at(0, 1), vertically: 1) == at(0, 4))
    }

    @Test func rowTooShortForTheColumnGivesItsLastCell() {
        // a3 a4 has no third column.
        #expect(grid.moved(at(0, 2), vertically: 1) == at(0, 4))
        // b6 is alone in its row.
        #expect(grid.moved(at(1, 5), vertically: 1) == at(1, 6))
        #expect(grid.moved(at(1, 4), vertically: 1) == at(1, 6))
    }

    @Test func downCrossesIntoTheFirstRowOfTheNextSection() {
        #expect(grid.moved(at(0, 3), vertically: 1) == at(1, 0))
        #expect(grid.moved(at(0, 4), vertically: 1) == at(1, 1))
        // From b6 in the first column into c0 c1.
        #expect(grid.moved(at(1, 6), vertically: 1) == at(2, 0))
    }

    @Test func upCrossesIntoTheLastRowOfThePreviousSection() {
        #expect(grid.moved(at(1, 0), vertically: -1) == at(0, 3))
        // The last row of A has no third column.
        #expect(grid.moved(at(1, 2), vertically: -1) == at(0, 4))
        #expect(grid.moved(at(2, 1), vertically: -1) == at(1, 6))
    }

    @Test func upInTheFirstRowAndDownInTheLastStayWhereTheyAre() {
        #expect(grid.moved(at(0, 0), vertically: -1) == at(0, 0))
        #expect(grid.moved(at(0, 2), vertically: -1) == at(0, 2))
        #expect(grid.moved(at(2, 0), vertically: 1) == at(2, 0))
        #expect(grid.moved(at(2, 1), vertically: 1) == at(2, 1))
    }

    @Test func manyRowsAtOnceKeepTheColumnPastAShortRow() {
        // Two rows down from a2 passes a3 a4, which has no third column, and lands in it again.
        #expect(grid.moved(at(0, 2), vertically: 2) == at(1, 2))
        #expect(grid.moved(at(1, 2), vertically: -2) == at(0, 2))
    }

    @Test func manyRowsAtOnceStopAtTheFirstAndTheLastRow() {
        #expect(grid.moved(at(1, 4), vertically: -10) == at(0, 1))
        #expect(grid.moved(at(0, 2), vertically: 10) == at(2, 1))
    }
}
