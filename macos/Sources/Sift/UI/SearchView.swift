import AppKit
import SiftBridge
import SwiftUI

struct SearchView: View {
    @Bindable var model: SearchModel
    @Bindable var answers: AnswerModel
    let widgets: PluginWidgetsModel
    let onPerform: (SearchAction) -> Void
    @AppStorage(FileSearchSetting.key) private var searchesFiles = true
    @AppStorage(QuickAISetting.key) private var hasQuickAI = true

    /// Small before the user types, then always the same, so that it stays still.
    static func height(for model: SearchModel, widgets: PluginWidgetsModel, atMost maximum: CGFloat) -> CGFloat {
        guard model.isStart, model.selectedAction == nil, !model.isPreviewing, widgets.overlay == nil else { return maximum }
        let cards = widgets.shown.isEmpty ? 0 : PluginWidgetsView.height
        guard !model.results.isEmpty || cards > 0 else { return PanelSearchField.height }
        let rows = CGFloat(model.results.count) * ResultRow.height + CGFloat(model.headers.count) * GroupHeader.height
        return min(PanelSearchField.height + cards + rows + PanelLayout.listInset + PanelLayout.footerHeight, maximum)
    }

    var body: some View {
        VStack(spacing: 0) {
            // One field for both, so that it keeps the keyboard.
            PanelSearchField(
                symbol: answers.isOpen ? "sparkles" : "magnifyingglass", prompt: prompt,
                text: answers.isOpen ? $answers.draft : $model.query,
                isLoading: answers.isOpen ? answers.isAnswering : model.isSearching
            )
            if answers.isOpen {
                AnswerView(model: answers)
                answerFooter
            } else if !model.isStart || !model.results.isEmpty || !widgets.shown.isEmpty {
                if !widgets.shown.isEmpty { PluginWidgetsView(model: widgets) }
                if model.results.isEmpty, model.isStart {
                    Spacer(minLength: 0)
                } else if model.results.isEmpty {
                    Text(model.isSearching ? "" : canAsk ? "No results. Press ⇥ to ask Claude." : "No results")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if model.isPreviewing {
                    preview
                } else {
                    list
                }
                footer
            }
        }
        .panelBackground()
        .onChange(of: model.query) { _, query in answers.queryChanged(query) }
        .overlay(alignment: .bottomTrailing) {
            if let selectedAction = model.selectedAction {
                ActionMenu(
                    entries: model.actions.map { ActionMenu.Entry(title: $0.title, keys: $0.keys) },
                    selection: selectedAction, onPerform: { onPerform(model.actions[$0]) }
                )
            }
            widgetOverlay
        }
    }

    @ViewBuilder
    private var widgetOverlay: some View {
        switch widgets.overlay {
        case .actions(let actions, let selection):
            ActionMenu(entries: actions.menuEntries, selection: selection) { widgets.perform(at: $0) }
        case .confirmation(let action):
            PluginConfirmation(action: action)
        case nil:
            EmptyView()
        }
    }

    private var prompt: String {
        if answers.isOpen { return "Ask a follow-up" }
        return switch (searchesFiles, hasQuickAI) {
        case (true, true): "Search apps and files, calculate, or ask"
        case (true, false): "Search apps and files, or calculate"
        case (false, true): "Search apps, calculate, or ask"
        case (false, false): "Search apps or calculate"
        }
    }

    private var canAsk: Bool { hasQuickAI && AnswerModel.canAsk(model.query) }

    private var answerFooter: some View {
        PanelFooter {
            Text(answers.source)
        } keys: {
            KeyHint(action: "Back", keys: "esc")
            if !answers.draft.isEmpty {
                KeyHint(action: "Ask")
            } else if !answers.isAnswering, answers.turns.last?.answer.isEmpty == false {
                KeyHint(action: "Copy")
            }
        }
    }

    @ViewBuilder
    private var preview: some View {
        if let path = model.selectedResult?.pathInFinder {
            FilePreview(path: path)
                .clipShape(RoundedRectangle(cornerRadius: PanelLayout.rowCornerRadius))
                .padding(.horizontal, PanelLayout.listInset)
        } else {
            Text("No preview")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var list: some View {
        let lookalikes = model.results.lookalikeCheckouts
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(model.results.enumerated()), id: \.offset) { index, result in
                        // Together, so that scrolling to a row also shows its title.
                        VStack(spacing: 0) {
                            if let title = model.headers[index] { GroupHeader(title: title) }
                            ResultRow(
                                result: result, query: model.query, command: command(for: result),
                                isSelected: index == model.selection && widgets.selected == nil,
                                isFavorite: result.id.map(model.favorites.contains) ?? false,
                                // Otherwise the title of its group says it.
                                showsKind: model.headers.isEmpty || model.isStart,
                                showsFullPath: result.checkout.map { lookalikes.contains($0.root) } ?? false
                            )
                            .onTapGesture {
                                model.selection = index
                                onPerform(NSEvent.modifierFlags.contains(.command) ? .showInFinder : .open)
                            }
                        }
                    }
                }
                .padding(.horizontal, PanelLayout.listInset)
            }
            .scrollIndicators(.never)
            .fadingBottomEdge()
            .onChange(of: model.selection) { _, selection in proxy.scrollTo(selection) }
        }
    }

    private var footer: some View {
        PanelFooter {
            if let message = widgets.message {
                PluginMessageView(message: message)
            } else if model.isPreviewing, let selected = model.selectedResult {
                Text("\(selected.title), \(model.selection + 1) of \(model.results.count)").truncationMode(.middle)
            } else {
                Text(model.isIndexing ? "Reading your files. Until then, searching takes longer." : "Sift")
            }
        } keys: {
            if let widget = widgets.selected { widgetKeys(widget) } else { resultKeys }
        }
    }

    @ViewBuilder
    private func widgetKeys(_ widget: PluginWidgetModel) -> some View {
        if let first = widget.actions.returnFirst.first {
            KeyHint(action: "Actions", keys: "⌘K")
            KeyHint(action: first.title)
        } else if case .problem = widget.content {
            KeyHint(action: "Try Again")
        }
    }

    @ViewBuilder
    private var resultKeys: some View {
        if model.isPreviewing {
            KeyHint(action: "Back", keys: "esc")
        } else if canAsk {
            KeyHint(action: "Ask Claude", keys: "⇥")
        }
        if let selected = model.selectedResult {
            if let id = selected.id {
                KeyHint(
                    action: model.favorites.contains(id) ? "Unfavorite" : "Favorite", keys: SearchAction.addFavorite.keys
                )
                KeyHint(action: "Actions", keys: "⌘K")
            }
            KeyHint(action: selected.actionTitle)
        }
    }

    private func command(for result: SearchResult) -> LauncherCommand? {
        guard case .command(_, let id) = result else { return nil }
        return model.command(id: id)
    }
}

private struct ResultRow: View {
    static let height: CGFloat = 46

    let result: SearchResult
    let query: String
    /// Nil for everything else.
    let command: LauncherCommand?
    let isSelected: Bool
    let isFavorite: Bool
    let showsKind: Bool
    /// Because the tags don't tell where it is.
    let showsFullPath: Bool

    var body: some View {
        HStack(spacing: 12) {
            icon
            Text(result.title)
                .font(.system(size: 15, weight: .medium))
                .truncationMode(.middle)
                .layoutPriority(1)
            if let checkout = result.checkout { CheckoutTags(checkout: checkout).layoutPriority(2) }
            if let detail {
                Text(detail)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .truncationMode(.middle)
                    .layoutPriority(-1)  // The name matters more.
            }
            Spacer(minLength: 12)
            if isFavorite {
                Image(systemName: "star.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .accessibilityLabel("Favorite")
            }
            if showsKind {
                Text(result.kind)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
        }
        .lineLimit(1)
        .frame(height: Self.height)
        .panelRow(isSelected: isSelected)
    }

    @ViewBuilder
    private var icon: some View {
        switch result {
        case .calculation: SymbolIcon(symbol: "equal", color: .orange)
        case .app(_, let path), .folder(_, let path, _), .file(_, let path, _): IconView(source: .file(path))
        case .setting(_, let path): IconView(source: .settingsPage(path))
        case .command:
            switch command {
            case .builtIn(let command): SymbolIcon(symbol: command.symbol, color: .red)
            case .plugin(let command): PluginIcon(command: command)
            case nil: EmptyView()
            }
        case .webSearch: SymbolIcon(symbol: "globe", color: .blue)
        }
    }

    /// Tells apart results that share a name.
    private var detail: String? {
        switch result {
        case .calculation, .app, .setting: nil
        case .command: command?.pluginName
        case .webSearch: query.trimmingCharacters(in: .whitespaces)
        case .folder(_, let path, let checkout), .file(_, let path, let checkout):
            Self.location(of: path, in: showsFullPath ? nil : checkout)
        }
    }

    /// The parent folder: inside the checkout if there is one, otherwise the full path.
    private static func location(of path: String, in checkout: Checkout?) -> String? {
        let folder = (path as NSString).deletingLastPathComponent
        guard let checkout, path != checkout.root else {
            return (folder as NSString).abbreviatingWithTildeInPath
        }
        return folder == checkout.root ? nil : String(folder.dropFirst(checkout.root.count + 1))
    }
}

/// The repository a file belongs to, and the worktree if it is in one.
private struct CheckoutTags: View {
    let checkout: Checkout

    var body: some View {
        HStack(spacing: 6) {
            Text(checkout.repository)
                .fixedSize()
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 5))
            if let worktree = checkout.worktree {
                Label(worktree, systemImage: "arrow.triangle.branch")
                    .labelStyle(.titleAndIcon)
                    .truncationMode(.middle)
                    .frame(maxWidth: 200, alignment: .leading)
                    .fixedSize(horizontal: true, vertical: false)
                    .accessibilityLabel("Worktree \(worktree)")
            }
        }
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(.secondary)
    }
}

private extension [SearchResult] {
    /// The roots of checkouts whose tags are the same as those of another one,
    /// such as two clones in folders with the same name.
    var lookalikeCheckouts: Set<String> {
        let roots = Dictionary(grouping: compactMap(\.checkout)) { [$0.repository, $0.worktree] }
            .values.map { Set($0.map(\.root)) }
        return roots.filter { $0.count > 1 }.reduce(into: []) { $0.formUnion($1) }
    }
}

private extension SearchResult {
    /// Nil for what isn't in a Git repository.
    var checkout: Checkout? {
        switch self {
        case .folder(_, _, let checkout), .file(_, _, let checkout): checkout
        case .calculation, .app, .command, .setting, .webSearch: nil
        }
    }

    var title: String {
        switch self {
        case .calculation(let value): value
        case .app(let name, _), .command(let name, _), .setting(let name, _), .folder(let name, _, _), .file(let name, _, _): name
        case .webSearch: "Search \(WebSearch.engineName)"
        }
    }

    var kind: String {
        switch self {
        case .calculation: "Result"
        case .app: "App"
        case .command: "Command"
        case .setting: "System Settings"
        case .folder: "Folder"
        case .file: "File"
        case .webSearch: "Web"
        }
    }

    /// What Return does.
    var actionTitle: String {
        switch self {
        case .calculation: "Copy"
        case .app, .command, .setting, .folder, .file: "Open"
        case .webSearch: "Search"
        }
    }
}
