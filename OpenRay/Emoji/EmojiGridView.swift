import OpenRayCore
import SwiftUI

/// The emoji picker (docs/DESIGN.md §4.12): the grid of emoji for what is in the search field,
/// and under it the name of the selected one.
///
/// The model owns the selection and decides where to scroll; nothing here takes the keyboard,
/// which stays with the search field. The grid is drawn as rows, each a header or up to eight
/// cells, and not as a `LazyVGrid`: about 250 rows have an identity instead of about 1,900
/// cells, and scrolling to a row's ID moves a row at a time, as the result list does.
struct EmojiGridView: View {
    let model: EmojiPickerModel

    /// The size the emoji are drawn at. The feature draws the first ones at this size once
    /// at launch, so that the first frame finds them drawn.
    static let glyphSize: CGFloat = 32
    /// With the caption line under the grid, about four rows of cells show at once.
    static let rowHeight: CGFloat = 72

    /// The top of the content, above the first section header.
    private static let topID = "top"

    var body: some View {
        VStack(spacing: 0) {
            scrollingGrid
            Divider()
            captionLine
        }
    }

    private var scrollingGrid: some View {
        let grid = model.grid
        let selection = model.selection
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Color.clear.frame(height: 6).id(Self.topID)
                    ForEach(grid.rows) { row in
                        EmojiGridRow(row: row, grid: grid, selection: selection, model: model)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 6)
            }
            .onChange(of: ObjectIdentifier(model)) {
                // Every open of the picker makes a new model, and SwiftUI keeps this view for
                // it when the picker was also the last thing the panel showed. So the grid is
                // updated and not built again, which halves the time to the first frame, but
                // the scroll view is still where the last open left it.
                proxy.scrollTo(Self.topID, anchor: .top)
            }
            .onChange(of: model.scrollRequest) { _, request in
                guard let request else { return }
                // Not animated: a held arrow key repeats faster than an animation ends.
                switch request.target {
                case .top:
                    // The first row brings its section header into view with it.
                    proxy.scrollTo(Self.topID, anchor: .top)
                case .row(let id):
                    proxy.scrollTo(id)
                }
            }
        }
        .overlay {
            if let message = model.message {
                Text(message)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)
            }
        }
        // The launcher announces the selected row whenever it scrolls to it, and so does the
        // picker: on every arrow key and for every new grid. A new request ends the wait of
        // the one before, so a held arrow key does not queue an announcement for every cell.
        // The key changes with each open as well: every model numbers its requests from 1,
        // and this view is kept for the next model, so the request alone could be equal to
        // the last one of the open before and announce nothing.
        .task(id: AnnouncementKey(model: ObjectIdentifier(model), request: model.scrollRequest)) {
            try? await Task.sleep(for: .milliseconds(300))
            if Task.isCancelled {
                return
            }
            // Not once the launcher has gone: the announcement would be spoken over the app
            // the user went back to.
            guard model.isOnScreen, let emoji = model.selectedEmoji else { return }
            AccessibilityNotification.Announcement(emoji.name).post()
        }
    }

    /// The selected emoji's name as the data has it, "thumbs up" or "flag: United States".
    /// The line keeps its height while nothing is selected, so the grid above does not move.
    private var captionLine: some View {
        Text(verbatim: model.selectedEmoji?.name ?? " ")
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            // In line with the text of the section headers: the grid's 8 and the header's 10.
            .padding(.horizontal, 18)
            .padding(.vertical, 8)
    }

    /// What the announcement of the selected emoji waits on: the open and its last scroll.
    private struct AnnouncementKey: Equatable {
        let model: ObjectIdentifier
        let request: EmojiPickerModel.ScrollRequest?
    }
}

/// One row of the grid: a header, or cells.
///
/// A view of its own so that every element of the grid's `ForEach` is exactly one view. With
/// the `switch` written straight into the `ForEach`, SwiftUI cannot tell how many views an
/// element makes without making it, and the lazy stack went through all 250 rows to lay out
/// the six on screen.
private struct EmojiGridRow: View {
    let row: EmojiGrid.Row
    let grid: EmojiGrid
    let selection: EmojiGrid.Position?
    let model: EmojiPickerModel

    var body: some View {
        switch row {
        case .header(_, let title):
            SectionHeader(title: title)
        case .cells(_, let section, let indices):
            EmojiRow(
                emoji: Array(grid.sections[section].emoji[indices]),
                section: section, firstIndex: indices.lowerBound,
                selectedColumn: selectedColumn(in: indices, of: section),
                skinTone: model.skinTone, model: model
            )
            .equatable()
        }
    }

    /// The selected cell's column in this row; nil when the selection is in another row.
    private func selectedColumn(in indices: Range<Int>, of section: Int) -> Int? {
        guard let selection, selection.section == section else { return nil }
        if !indices.contains(selection.index) {
            return nil
        }
        return selection.index - indices.lowerBound
    }
}

/// One row of cells. It holds only what it draws, so that a move of the selection redraws the
/// row it left and the row it went to and no other.
private struct EmojiRow: View, Equatable {
    /// Up to eight, in the order they are drawn.
    let emoji: [Emoji]
    let section: Int
    /// The place of the first of them in its section.
    let firstIndex: Int
    let selectedColumn: Int?
    let skinTone: EmojiSkinTone
    /// For clicks.
    let model: EmojiPickerModel

    var body: some View {
        HStack(spacing: 0) {
            // Every column is drawn, empty or not, so that the cells of a short last row are
            // as wide as those of a full one.
            ForEach(0..<EmojiPickerModel.columns, id: \.self) { column in
                if column < emoji.count {
                    cell(emoji[column], column: column)
                } else {
                    Color.clear.frame(maxWidth: .infinity)
                }
            }
        }
        .frame(height: EmojiGridView.rowHeight)
    }

    private func cell(_ emoji: Emoji, column: Int) -> some View {
        let position = EmojiGrid.Position(section: section, index: firstIndex + column)
        let isSelected = column == selectedColumn
        return Text(verbatim: emoji.character(in: skinTone))
            .font(.system(size: EmojiGridView.glyphSize))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                Color.gray.opacity(isSelected ? 0.22 : 0),
                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
            )
            // The whole cell takes the click, not only the glyph.
            .contentShape(Rectangle())
            .onTapGesture(count: 2) {
                model.paste(at: position)
            }
            // At the same time as the double click, not after it has failed: a single click
            // would otherwise wait for the double-click interval before it selects.
            .simultaneousGesture(
                TapGesture().onEnded {
                    model.select(position)
                }
            )
            // The glyph alone would be read as the system's name for it, which can differ
            // from the name in the caption line.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: emoji.name))
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityAction {
                model.paste(at: position)
            }
    }

    // Written by hand so that it can be `nonisolated`, as `ResultRow` has it. The grid wraps
    // rows in `.equatable()`, so every stored property has to be compared here.
    nonisolated static func == (lhs: EmojiRow, rhs: EmojiRow) -> Bool {
        lhs.emoji == rhs.emoji && lhs.section == rhs.section && lhs.firstIndex == rhs.firstIndex
            && lhs.selectedColumn == rhs.selectedColumn && lhs.skinTone == rhs.skinTone
            && lhs.model === rhs.model
    }
}
