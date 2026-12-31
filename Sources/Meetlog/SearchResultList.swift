import AppKit
import MeetlogSearch

final class SearchResultList: NSScrollView, NSTableViewDataSource, NSTableViewDelegate {
    var loadSnippet: (SearchHit) async throws -> MarkedText? = { _ in nil }
    var onSelect: (SearchHit?) -> Void = { _ in }
    private let tableView = NSTableView()
    private var hits: [SearchHit] = []
    private var isUpdating = false

    init() {
        super.init(frame: .zero)
        let column = NSTableColumn()
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.style = .inset
        tableView.rowHeight = SearchResultCell.height
        tableView.allowsEmptySelection = false
        tableView.dataSource = self
        tableView.delegate = self
        tableView.setAccessibilityLabel("Results")
        documentView = tableView
        hasVerticalScroller = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    var selectedHit: SearchHit? {
        hits.indices.contains(tableView.selectedRow) ? hits[tableView.selectedRow] : nil
    }

    func show(_ newHits: [SearchHit], keepingSelection: Bool = false) {
        let selectedPath = keepingSelection ? selectedHit?.path : nil
        let keptRow = newHits.firstIndex { $0.path == selectedPath }
        hits = newHits
        isUpdating = true
        tableView.reloadData()
        select(keptRow ?? 0)
        isUpdating = false
    }

    func moveSelection(by offset: Int) {
        select(tableView.selectedRow + offset)
    }

    func cancelSnippets() {
        tableView.enumerateAvailableRowViews { rowView, _ in
            cancelSnippet(in: rowView)
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        hits.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let reusedCell = tableView.makeView(withIdentifier: SearchResultCell.identifier, owner: nil)
        let cell = reusedCell as? SearchResultCell ?? SearchResultCell()
        let hit = hits[row]
        cell.show(hit) { [loadSnippet] in try await loadSnippet(hit) }
        return cell
    }

    func tableView(_ tableView: NSTableView, didRemove rowView: NSTableRowView, forRow row: Int) {
        cancelSnippet(in: rowView)
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        if !isUpdating {
            onSelect(selectedHit)
        }
    }

    private func cancelSnippet(in rowView: NSTableRowView) {
        (rowView.view(atColumn: 0) as? SearchResultCell)?.cancelSnippet()
    }

    private func select(_ row: Int) {
        guard hits.indices.contains(row) else { return }
        tableView.selectRowIndexes([row], byExtendingSelection: false)
        tableView.scrollRowToVisible(row)
    }
}

private final class SearchResultCell: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("result")
    static let height: CGFloat = 76

    private let titleLabel = NSTextField(labelWithString: "")
    private let detailLabel = NSTextField(labelWithString: "")
    private let snippetLabel = NSTextField(wrappingLabelWithString: "")
    private var loading: Task<Void, Never>?

    init() {
        super.init(frame: .zero)
        identifier = Self.identifier
        titleLabel.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        titleLabel.lineBreakMode = .byTruncatingTail
        detailLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        detailLabel.textColor = .secondaryLabelColor
        detailLabel.lineBreakMode = .byTruncatingTail
        snippetLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        snippetLabel.maximumNumberOfLines = 2
        snippetLabel.cell?.truncatesLastVisibleLine = true
        snippetLabel.isSelectable = false

        let labels = NSStackView(views: [titleLabel, detailLabel, snippetLabel])
        labels.orientation = .vertical
        labels.alignment = .leading
        labels.spacing = 2
        labels.translatesAutoresizingMaskIntoConstraints = false
        addSubview(labels)
        for label in [titleLabel, detailLabel, snippetLabel] {
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        NSLayoutConstraint.activate([
            labels.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            labels.leadingAnchor.constraint(equalTo: leadingAnchor),
            labels.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    func show(_ hit: SearchHit, loadSnippet: @escaping () async throws -> MarkedText?) {
        let date = hit.date.formatted(date: .abbreviated, time: .shortened)
        titleLabel.stringValue = hit.title
        detailLabel.stringValue = [date, hit.company].compactMap(\.self).joined(separator: " · ")
        snippetLabel.stringValue = ""
        loading = Task {
            // A damaged index also stops the search itself, and the window says so then.
            guard let snippet = try? await loadSnippet(), !Task.isCancelled else { return }
            snippetLabel.attributedStringValue = Self.attributed(snippet)
        }
    }

    func cancelSnippet() {
        loading?.cancel()
    }

    private static func attributed(_ snippet: MarkedText) -> NSAttributedString {
        let size = NSFont.smallSystemFontSize
        let text = NSMutableAttributedString(
            string: snippet.text,
            attributes: [.font: NSFont.systemFont(ofSize: size), .foregroundColor: NSColor.labelColor])
        for mark in snippet.marks {
            text.addAttribute(.font, value: NSFont.boldSystemFont(ofSize: size), range: mark)
        }
        return text
    }
}
