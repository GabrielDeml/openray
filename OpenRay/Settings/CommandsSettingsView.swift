import AppKit
import OpenRayCore
import SwiftUI

extension SettingsPane {
    static let commandsID = "commands"

    static func commands(
        model: CommandsSettingsModel, commandHotKeys: CommandHotKeys,
        launcherHotKey: LauncherHotKey
    ) -> SettingsPane {
        SettingsPane(
            id: commandsID, title: "Commands", systemImage: "command", order: 10,
            makeView: {
                AnyView(
                    CommandsSettingsView(
                        model: model, commandHotKeys: commandHotKeys,
                        launcherHotKey: launcherHotKey))
            })
    }
}

/// Settings › Commands: which items show up in search, under which aliases and with which
/// global hotkey, the quicklinks, and the order of the fallback list.
struct CommandsSettingsView: View {
    private enum Tab: Hashable {
        case items
        case quicklinks
        case fallback
    }

    @Bindable var model: CommandsSettingsModel
    let commandHotKeys: CommandHotKeys
    let launcherHotKey: LauncherHotKey
    @State private var tab = Tab.items

    var body: some View {
        VStack(spacing: 0) {
            Picker("Section", selection: $tab) {
                Text("Items").tag(Tab.items)
                Text("Quicklinks").tag(Tab.quicklinks)
                Text("Fallback").tag(Tab.fallback)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(12)

            switch tab {
            case .items:
                CommandItemsList(
                    model: model, commandHotKeys: commandHotKeys, launcherHotKey: launcherHotKey)
            case .quicklinks:
                QuicklinkList(
                    model: model, commandHotKeys: commandHotKeys, launcherHotKey: launcherHotKey)
            case .fallback: FallbackList(model: model)
            }

            if let error = model.errorMessage ?? commandHotKeys.errorMessage {
                Label {
                    Text(error)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                }
                .font(.callout)
                .foregroundStyle(.red)
                .padding(8)
            }
        }
        .onAppear {
            model.start()
            // What was refused the last time the pane was used is no longer news.
            commandHotKeys.clearRefusals()
            showItemsIfAskedFor()
        }
        .onChange(of: model.itemToShow) { _, _ in
            showItemsIfAskedFor()
        }
    }

    /// "Add Alias…" and "Set Hotkey…" in the launcher open the pane for one item, which is in
    /// the list of items.
    private func showItemsIfAskedFor() {
        guard model.itemToShow != nil else { return }
        tab = .items
        model.itemToShow = nil
    }
}

// MARK: - Items

private struct CommandItemsList: View {
    @Bindable var model: CommandsSettingsModel
    let commandHotKeys: CommandHotKeys
    let launcherHotKey: LauncherHotKey
    @FocusState private var focusedAliasField: ItemID?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("Kind", selection: $model.scope) {
                    Text("Commands").tag(CommandsSettingsModel.Scope.commands)
                    Text("Applications").tag(CommandsSettingsModel.Scope.applications)
                }
                .labelsHidden()
                .fixedSize()
                TextField("Filter", text: $model.filter)
                    .textFieldStyle(.roundedBorder)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)

            if let summary = failedHotKeysSummary {
                Label {
                    Text(summary)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                }
                .font(.callout)
                .foregroundStyle(.red)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
            }

            List(model.rows) { row in
                CommandItemRow(
                    row: row, model: model, commandHotKeys: commandHotKeys,
                    launcherHotKey: launcherHotKey, focusedAliasField: $focusedAliasField)
            }
            .listStyle(.inset)
        }
        // A quicklink added or deleted on the next tab changes what there is to list here.
        .onAppear {
            model.reloadItems()
        }
    }

    /// Names the items whose hotkey is not registered. Each row says why, but a hotkey that
    /// failed at launch would otherwise be one row among two hundred, in a list that may be
    /// showing the other kind of item.
    private var failedHotKeysSummary: LocalizedStringResource? {
        var titles: [String] = []
        for id in commandHotKeys.failures.keys {
            if let title = commandHotKeys.title(of: id) {
                titles.append(title)
            }
        }
        if titles.isEmpty { return nil }

        titles.sort { first, second in
            first.localizedStandardCompare(second) == .orderedAscending
        }
        let names = titles.formatted(.list(type: .and))
        return "Hotkeys that are not working: \(names)."
    }
}

private struct CommandItemRow: View {
    let row: CommandsSettingsModel.Row
    let model: CommandsSettingsModel
    let commandHotKeys: CommandHotKeys
    let launcherHotKey: LauncherHotKey
    var focusedAliasField: FocusState<ItemID?>.Binding

    /// What the alias field holds while it is being edited. The stored aliases replace it when
    /// they change.
    @State private var aliasText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            controls
            ItemHotKeyProblem(item: row.id, commandHotKeys: commandHotKeys)
        }
    }

    private var controls: some View {
        HStack(spacing: 8) {
            IconView(icon: row.icon)
            VStack(alignment: .leading, spacing: 1) {
                Text(row.title)
                Text(row.kindLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 8)

            TextField("Alias", text: $aliasText)
                .textFieldStyle(.roundedBorder)
                .frame(width: 110)
                .focused(focusedAliasField, equals: row.id)
                .onSubmit(saveAliases)
                .help("Short names this item is found by, separated by commas")

            ItemHotKeyControls(
                item: row.id, title: row.title, commandHotKeys: commandHotKeys,
                launcherHotKey: launcherHotKey)

            Toggle("In Search", isOn: isShownInSearch)
                .help("Show this item in search results")
            Toggle("Enabled", isOn: isEnabled)
                .help("A disabled item is not available anywhere in OpenRay")
        }
        .toggleStyle(.checkbox)
        .onAppear {
            aliasText = row.aliasText
            takeFocusIfAskedFor()
        }
        .onChange(of: row.aliasText) { _, stored in
            aliasText = stored
        }
        .onChange(of: model.itemToFocus) { _, _ in
            takeFocusIfAskedFor()
        }
        // Leaving the field saves too, like pressing Return in it.
        .onChange(of: focusedAliasField.wrappedValue) { previous, _ in
            if previous == row.id {
                saveAliases()
            }
        }
    }

    /// "Add Alias…" in the launcher opens the pane for one item. Its row takes the keyboard,
    /// and does so from here because the row may only come to exist with the filter that the
    /// same request set.
    private func takeFocusIfAskedFor() {
        guard model.itemToFocus == row.id else { return }
        focusedAliasField.wrappedValue = row.id
        model.itemToFocus = nil
    }

    private func saveAliases() {
        if aliasText == row.aliasText { return }
        Task { await model.setAliases(aliasText, for: row.id) }
    }

    // The switches show what the store holds. A change goes to the store, and the row is
    // drawn again when the model has heard of it.

    private var isShownInSearch: Binding<Bool> {
        Binding(
            get: { !row.isHidden },
            set: { isShown in
                Task { await model.setHidden(!isShown, for: row.id) }
            })
    }

    private var isEnabled: Binding<Bool> {
        Binding(
            get: { row.isEnabled },
            set: { isEnabled in
                Task { await model.setEnabled(isEnabled, for: row.id) }
            })
    }
}

// MARK: - Hotkey of an item

/// The recorder for an item's global hotkey and the button that removes it. The rows of the
/// items and of the quicklinks both have it: a quicklink is an item too, and its hotkey is the
/// same one in either list.
private struct ItemHotKeyControls: View {
    let item: ItemID
    let title: String
    let commandHotKeys: CommandHotKeys
    let launcherHotKey: LauncherHotKey

    var body: some View {
        let hotKey = commandHotKeys.hotKey(for: item)
        let hasHotKey = hotKey != nil
        // A row can be on screen before the hotkeys know its item: right after launch, and
        // for a moment after a quicklink was added. A chord recorded then would be dropped.
        let canRecord = commandHotKeys.canRecordHotKey(for: item)

        HStack(spacing: 4) {
            CommandHotKeyRecorder(
                item: item, title: title, hotKey: hotKey, isEnabled: canRecord,
                commandHotKeys: commandHotKeys, launcherHotKey: launcherHotKey
            )
            .fixedSize()
            .help(
                "The global hotkey that runs this item. Click, then type a shortcut. Esc cancels and Delete removes the hotkey."
            )

            // Without a hotkey the button is still there, invisible, so that the recorders of
            // all rows stand in one column.
            Button {
                Task { await commandHotKeys.clear(item) }
            } label: {
                Image(systemName: "xmark.circle.fill")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Clear hotkey")
            .help("Remove the hotkey")
            .opacity(hasHotKey ? 1 : 0)
            .disabled(!hasHotKey)
            .accessibilityHidden(!hasHotKey)
        }
    }
}

/// A red line that says what is wrong with an item's hotkey, and nothing while it is fine.
private struct ItemHotKeyProblem: View {
    let item: ItemID
    let commandHotKeys: CommandHotKeys

    var body: some View {
        if let problem {
            Label {
                Text(problem)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
            }
            .font(.callout)
            .foregroundStyle(.red)
        }
    }

    /// Why the chord last tried for the item was refused, or else why the one it has is not
    /// registered. Composed here because naming a chord takes the keyboard layout, as for the
    /// launcher's hotkey in the General pane.
    private var problem: LocalizedStringResource? {
        if let refusal = commandHotKeys.refusals[item] {
            switch refusal {
            case .opensLauncher(let hotKey):
                return opensLauncherMessage(for: hotKey)
            case .belongsTo(let hotKey, let itemTitle):
                let chord = HotKeyFormatter.string(for: hotKey)
                return "\(chord) is the hotkey of “\(itemTitle)”."
            case .notRegistered(let failure):
                return message(for: failure)
            }
        }
        if let failure = commandHotKeys.failures[item] {
            return message(for: failure)
        }
        return nil
    }

    private func message(for failure: HotKeyFailure) -> LocalizedStringResource {
        let chord = HotKeyFormatter.string(for: failure.hotKey)
        switch failure.error {
        case .inUseByAnotherApp:
            return HotKeyFormatter.inUseByAnotherAppMessage(chord: chord)
        case .rejected(let status):
            return HotKeyFormatter.rejectedMessage(chord: chord, status: status)
        case .heldBySlot(.launcher):
            // The launcher is on this chord although it is not refused as the stored one: as
            // its fallback, or because it was given the chord while this item was gone.
            return opensLauncherMessage(for: failure.hotKey)
        case .heldBySlot(.command):
            return "OpenRay already uses \(chord) for another command."
        }
    }

    private func opensLauncherMessage(for hotKey: HotKey) -> LocalizedStringResource {
        let chord = HotKeyFormatter.string(for: hotKey)
        return "\(chord) opens the launcher."
    }
}

// MARK: - Quicklinks

private struct QuicklinkList: View {
    let model: CommandsSettingsModel
    let commandHotKeys: CommandHotKeys
    let launcherHotKey: LauncherHotKey
    /// The quicklink in the editor; nil while the editor is closed.
    @State private var draft: Quicklink?

    var body: some View {
        VStack(spacing: 0) {
            List(model.quicklinks) { quicklink in
                QuicklinkRow(
                    quicklink: quicklink, model: model, commandHotKeys: commandHotKeys,
                    launcherHotKey: launcherHotKey
                ) {
                    draft = quicklink
                }
            }
            .listStyle(.inset)

            HStack {
                Button("Add Quicklink…") {
                    draft = Quicklink(name: "", template: "https://", createdAt: Date())
                }
                Spacer()
                Text("{query} in a link stands for what you type after the quicklink's name.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding(12)
        }
        .sheet(item: $draft) { quicklink in
            QuicklinkEditor(quicklink: quicklink, model: model) {
                draft = nil
            }
        }
    }
}

private struct QuicklinkRow: View {
    let quicklink: Quicklink
    let model: CommandsSettingsModel
    let commandHotKeys: CommandHotKeys
    let launcherHotKey: LauncherHotKey
    /// Opens the editor on this quicklink.
    let edit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            controls
            // The switch is on the quicklink's row in the list of items. Without this line a
            // hotkey recorded here would show as set and do nothing.
            if !model.isEnabled(quicklink) {
                Text("Disabled in the Items tab: it is not in search and its hotkey does nothing.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            ItemHotKeyProblem(item: quicklink.itemID, commandHotKeys: commandHotKeys)
        }
    }

    private var controls: some View {
        HStack(spacing: 8) {
            IconView(icon: QuicklinkSource.icon(of: quicklink))
            VStack(alignment: .leading, spacing: 1) {
                Text(quicklink.name)
                Text(quicklink.template)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .truncationMode(.middle)
            Spacer(minLength: 8)

            ItemHotKeyControls(
                item: quicklink.itemID, title: quicklink.name, commandHotKeys: commandHotKeys,
                launcherHotKey: launcherHotKey)

            Button("Edit", action: edit)
            Button("Delete", role: .destructive) {
                Task { await model.deleteQuicklink(quicklink.id) }
            }
        }
    }
}

private struct QuicklinkEditor: View {
    @State var quicklink: Quicklink
    let model: CommandsSettingsModel
    let close: () -> Void

    var body: some View {
        let problem = model.problem(with: quicklink)

        VStack(alignment: .leading, spacing: 12) {
            Form {
                TextField("Name", text: $quicklink.name)
                TextField("Link", text: $quicklink.template)
                TextField(
                    "Icon", text: iconText, prompt: Text("An emoji, or sf: and a symbol name"))
                LabeledContent("Open With") {
                    HStack {
                        Text(openWithName)
                            .foregroundStyle(quicklink.openWith == nil ? .secondary : .primary)
                        Spacer()
                        if quicklink.openWith != nil {
                            Button("Default App") {
                                quicklink.openWith = nil
                            }
                        }
                        Button("Choose…", action: chooseApp)
                    }
                }
            }

            if let problem {
                Text(problem)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: close)
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    Task {
                        await model.save(quicklink)
                        close()
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(problem != nil)
            }
        }
        .padding(20)
        .frame(width: 460)
    }

    /// An empty field stores no icon, which gives the quicklink the default one.
    private var iconText: Binding<String> {
        Binding(
            get: { quicklink.icon ?? "" },
            set: { text in quicklink.icon = text.isEmpty ? nil : text })
    }

    private var openWithName: String {
        guard let bundleID = quicklink.openWith else {
            return String(localized: "Default app for the link")
        }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            // The app has been uninstalled; the link then opens with the default app.
            return bundleID
        }
        return FileManager.default.displayName(atPath: url.path(percentEncoded: false))
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(filePath: "/Applications", directoryHint: .isDirectory)
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        // An app without a bundle identifier cannot be stored, so the choice is left as it was.
        if let bundleID = Bundle(url: url)?.bundleIdentifier {
            quicklink.openWith = bundleID
        }
    }
}

// MARK: - Fallback

private struct FallbackList: View {
    let model: CommandsSettingsModel

    var body: some View {
        VStack(spacing: 0) {
            List {
                ForEach(model.fallbackRows) { row in
                    HStack {
                        Image(systemName: "line.3.horizontal")
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                        if let title = row.title {
                            Text(title)
                            Spacer()
                            Button("Remove") {
                                Task { await model.removeFallback(row.id) }
                            }
                        } else {
                            // An entry for a feature of a later version keeps its place. It
                            // has no Remove button, because nothing here could add it back.
                            Text("\(row.id.local) (not available yet)")
                                .foregroundStyle(.secondary)
                            Spacer()
                        }
                    }
                }
                .onMove { source, destination in
                    Task { await model.moveFallback(fromOffsets: source, toOffset: destination) }
                }
            }
            .listStyle(.inset)

            HStack {
                Menu("Add") {
                    ForEach(model.fallbackCandidates) { candidate in
                        Button(candidate.title) {
                            Task { await model.addFallback(candidate.id) }
                        }
                    }
                }
                .fixedSize()
                .disabled(model.fallbackCandidates.isEmpty)
                Spacer()
                Text("Shown in this order when a search finds nothing. Drag to reorder.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding(12)
        }
    }
}
