import Foundation

/// The emoji picker's grid as arithmetic (docs/DESIGN.md §4.12): which emoji are in which row,
/// and where the arrow keys move the selection. The view draws `rows` and nothing else decides
/// the layout, so what the keys do can be tested here.
///
/// Every section starts on a row of its own. A section's last row can be short, and the arrows
/// treat the grid as one list of rows, from the first section to the last.
public struct EmojiGrid: Sendable, Equatable {
    /// "Frequently Used", one of Unicode's groups, or the matches of a search.
    public struct Section: Sendable, Equatable {
        /// Unique within the grid. The view's row IDs are made from it.
        public var id: String
        /// The header above the section. nil for the matches of a search, which have none.
        public var title: String?
        public var emoji: [Emoji]

        public init(id: String, title: String?, emoji: [Emoji]) {
            self.id = id
            self.title = title
            self.emoji = emoji
        }
    }

    /// A cell of the grid.
    public struct Position: Sendable, Hashable {
        public var section: Int
        /// The emoji's place within its section, not within its row.
        public var index: Int

        public init(section: Int, index: Int) {
            self.section = section
            self.index = index
        }
    }

    /// One line of the view, top to bottom.
    public enum Row: Sendable, Equatable, Identifiable {
        case header(id: String, title: String)
        /// Up to `columns` cells: the emoji of `section` at `indices`.
        case cells(id: String, section: Int, indices: Range<Int>)

        public var id: String {
            switch self {
            case .header(let id, _): return id
            case .cells(let id, _, _): return id
            }
        }
    }

    public let sections: [Section]
    public let columns: Int
    public let rows: [Row]

    /// - Parameter sections: In the order they are shown. A section without emoji is left
    ///   out, header and all.
    public init(sections: [Section], columns: Int) {
        var keptSections: [Section] = []
        for section in sections where !section.emoji.isEmpty {
            keptSections.append(section)
        }

        var rows: [Row] = []
        for (sectionIndex, section) in keptSections.enumerated() {
            if let title = section.title {
                rows.append(.header(id: section.id + "-header", title: title))
            }
            var rowInSection = 0
            var rowStart = 0
            while rowStart < section.emoji.count {
                let rowEnd = min(rowStart + columns, section.emoji.count)
                let id = Self.cellsRowID(sectionID: section.id, rowInSection: rowInSection)
                rows.append(.cells(id: id, section: sectionIndex, indices: rowStart..<rowEnd))
                rowInSection += 1
                rowStart = rowEnd
            }
        }

        self.sections = keptSections
        self.columns = columns
        self.rows = rows
    }

    /// The first cell, which is selected when the grid is shown. nil when the grid is empty.
    public var first: Position? {
        if sections.isEmpty {
            return nil
        }
        return Position(section: 0, index: 0)
    }

    /// nil for a position that is not in this grid, such as one of the grid before.
    public func emoji(at position: Position) -> Emoji? {
        if position.section < 0 || position.section >= sections.count {
            return nil
        }
        let emoji = sections[position.section].emoji
        if position.index < 0 || position.index >= emoji.count {
            return nil
        }
        return emoji[position.index]
    }

    /// ← and →: the cell `steps` places on in reading order, left to right and then on to the
    /// start of the next row, also when that row is in the next section. Stops at the first
    /// and the last cell of the grid.
    public func moved(_ position: Position, sideways steps: Int) -> Position {
        // The cell's place in reading order over the whole grid.
        var place = position.index
        for section in 0..<position.section {
            place += sections[section].emoji.count
        }

        var cellCount = 0
        for section in sections {
            cellCount += section.emoji.count
        }
        let newPlace = min(max(place + steps, 0), cellCount - 1)

        var section = 0
        var index = newPlace
        while index >= sections[section].emoji.count {
            index -= sections[section].emoji.count
            section += 1
        }
        return Position(section: section, index: index)
    }

    /// ↑ and ↓: the cell in the same column `steps` rows further down, or up when negative,
    /// also across sections. A row too short to have that column gives its last cell. Stops
    /// at the first and the last row of the grid, where the selection stays where it is.
    public func moved(_ position: Position, vertically steps: Int) -> Position {
        let column = position.index % columns

        // The cell's row counted over the whole grid, headers left out.
        var row = position.index / columns
        for section in 0..<position.section {
            row += rowCount(ofSection: section)
        }

        var totalRowCount = 0
        for section in sections.indices {
            totalRowCount += rowCount(ofSection: section)
        }
        let newRow = min(max(row + steps, 0), totalRowCount - 1)

        var section = 0
        var rowInSection = newRow
        while rowInSection >= rowCount(ofSection: section) {
            rowInSection -= rowCount(ofSection: section)
            section += 1
        }
        let lastIndex = sections[section].emoji.count - 1
        let index = min(rowInSection * columns + column, lastIndex)
        return Position(section: section, index: index)
    }

    /// The ID of the row of cells the position is in, to scroll to.
    public func rowID(of position: Position) -> String {
        let sectionID = sections[position.section].id
        return Self.cellsRowID(sectionID: sectionID, rowInSection: position.index / columns)
    }

    /// Whether the position is in the grid's first row of cells. Scrolling to it has to show
    /// the header above it too.
    public func isInFirstRow(_ position: Position) -> Bool {
        position.section == 0 && position.index < columns
    }

    private func rowCount(ofSection section: Int) -> Int {
        let emojiCount = sections[section].emoji.count
        return (emojiCount + columns - 1) / columns
    }

    private static func cellsRowID(sectionID: String, rowInSection: Int) -> String {
        "\(sectionID)-\(rowInSection)"
    }
}
