import AppKit
import MeetlogSearch

@MainActor
final class SearchWindow: NSObject, NSWindowDelegate {
    private let index: SearchIndex
    private let onClose: () -> Void
    private let window: NSWindow
    private let searchField = NSSearchField()
    private let companyMenu = NSPopUpButton()
    private let resultList = SearchResultList()
    private let readingView = SearchReadingView()
    private let splitView = NSSplitView()
    private let messageLabel = NSTextField(wrappingLabelWithString: "")
    private let (syncRequests, syncRequest) = AsyncStream.makeStream(
        of: Void.self, bufferingPolicy: .bufferingNewest(1))
    private var syncing: Task<Void, Never>?
    private var searching: Task<Void, Never>?
    private var reading: Task<Void, Never>?
    private var isSynced = false
    private var companies: [String] = []
    private var searchedText = ""
    private var searchedCompany: String?

    init(index: SearchIndex, onClose: @escaping () -> Void) {
        self.index = index
        self.onClose = onClose
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 860, height: 560),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: true)
        super.init()
        window.title = "Search Transcripts"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentMinSize = NSSize(width: 560, height: 320)
        layOut()
        window.center()
        window.setFrameAutosaveName("Search")
        window.initialFirstResponder = searchField

        searchField.delegate = self
        searchField.target = self
        searchField.action = #selector(searchChanged)
        companyMenu.target = self
        companyMenu.action = #selector(searchChanged)
        companyMenu.isHidden = true
        resultList.loadSnippet = { [index] in try await index.snippet(of: $0) }
        resultList.onSelect = { [weak self] in self?.read($0) }
        syncing = Task { [weak self, syncRequests] in
            for await _ in syncRequests {
                await self?.syncIndex()
            }
        }
        sync()
    }

    func show() {
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(searchField)
    }

    func sync() {
        syncRequest.yield()
    }

    func windowDidBecomeKey(_ notification: Notification) {
        sync()
    }

    func windowWillClose(_ notification: Notification) {
        syncing?.cancel()
        searching?.cancel()
        reading?.cancel()
        resultList.show([])
        Task { [index] in await index.close() }
        window.delegate = nil
        onClose()
    }

    @objc private func searchChanged() {
        // The field also sends its action for Return, and a new search would then lose the chosen result.
        let isSameSearch = searchField.stringValue == searchedText && chosenCompany == searchedCompany
        if isSynced, !isSameSearch {
            search(keepingSelection: false)
        }
    }

    private func syncIndex() async {
        do {
            let sync = try await index.sync()
            guard !Task.isCancelled else { return }
            showCompanies(sync.companies)
            let isCompanyGone = chosenCompany != searchedCompany
            if sync.hasChanges || !isSynced || isCompanyGone {
                isSynced = true
                search(keepingSelection: true)
            }
        } catch {
            fail(error)
        }
    }

    private func search(keepingSelection: Bool) {
        let text = searchField.stringValue
        let company = chosenCompany
        searchedText = text
        searchedCompany = company
        searching?.cancel()
        resultList.cancelSnippets()
        searching = Task {
            do {
                let hits = try await index.hits(for: text, company: company)
                guard !Task.isCancelled else { return }
                show(hits, for: text, keepingSelection: keepingSelection)
            } catch {
                fail(error)
            }
        }
    }

    private func show(_ hits: [SearchHit], for text: String, keepingSelection: Bool) {
        let isSearchEmpty = text.allSatisfy(\.isWhitespace)
        show(message: isSearchEmpty ? "There are no transcripts yet." : "Nothing was found.", isShown: hits.isEmpty)
        resultList.show(hits, keepingSelection: keepingSelection)
        read(resultList.selectedHit)
    }

    private func show(message: String, isShown: Bool) {
        messageLabel.stringValue = message
        messageLabel.isHidden = !isShown
        splitView.isHidden = isShown
    }

    private func fail(_ error: any Error) {
        guard !Task.isCancelled else { return }
        // The full error can hold a file path, and with it the title of a meeting.
        let failure = error as NSError
        logger.error("Search failed: \(failure.domain, privacy: .public) \(failure.code, privacy: .public)")
        isSynced = false
        searching?.cancel()
        reading?.cancel()
        resultList.cancelSnippets()
        show(message: "The search does not work because its index could not be built.", isShown: true)
    }

    private func read(_ hit: SearchHit?) {
        reading?.cancel()
        guard let hit else {
            readingView.show(nil)
            return
        }
        reading = Task {
            do {
                let transcript = try await index.transcript(of: hit)
                guard !Task.isCancelled else { return }
                readingView.show(transcript)
            } catch {
                fail(error)
            }
        }
    }

    private var chosenCompany: String? {
        companyMenu.selectedItem?.representedObject as? String
    }

    private func showCompanies(_ newCompanies: [String]) {
        guard newCompanies != companies else { return }
        let chosen = chosenCompany
        companies = newCompanies
        companyMenu.removeAllItems()
        companyMenu.addItem(withTitle: "All Companies")
        for company in companies.sorted(by: { $0.localizedStandardCompare($1) == .orderedAscending }) {
            let item = NSMenuItem(title: company, action: nil, keyEquivalent: "")
            item.representedObject = company
            companyMenu.menu?.addItem(item)
            if company == chosen {
                companyMenu.select(item)
            }
        }
        companyMenu.isHidden = companies.isEmpty
    }
}

extension SearchWindow: NSSearchFieldDelegate {
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.moveDown):
            resultList.moveSelection(by: 1)
        case #selector(NSResponder.moveUp):
            resultList.moveSelection(by: -1)
        case #selector(NSResponder.cancelOperation):
            searchField.stringValue = ""
            searchChanged()
        default:
            return false
        }
        return true
    }
}

extension SearchWindow {
    private func layOut() {
        searchField.placeholderString = "Search"
        searchField.sendsSearchStringImmediately = true
        searchField.setAccessibilityLabel("Search transcripts")
        companyMenu.setAccessibilityLabel("Company")
        companyMenu.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        messageLabel.alignment = .center
        messageLabel.textColor = .secondaryLabelColor
        messageLabel.isHidden = true

        splitView.isVertical = true
        splitView.dividerStyle = .thin
        splitView.addArrangedSubview(resultList)
        splitView.addArrangedSubview(readingView)
        splitView.setHoldingPriority(.defaultLow + 1, forSubviewAt: 0)

        let bar = NSStackView(views: [searchField, companyMenu])
        let content = NSView()
        for view in [bar, splitView, messageLabel] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: content.topAnchor, constant: 12),
            bar.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            bar.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
            splitView.topAnchor.constraint(equalTo: bar.bottomAnchor, constant: 12),
            splitView.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            splitView.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            splitView.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            messageLabel.centerXAnchor.constraint(equalTo: splitView.centerXAnchor),
            messageLabel.centerYAnchor.constraint(equalTo: splitView.centerYAnchor),
            messageLabel.widthAnchor.constraint(lessThanOrEqualTo: splitView.widthAnchor, constant: -40),
            resultList.widthAnchor.constraint(greaterThanOrEqualToConstant: 220),
            readingView.widthAnchor.constraint(greaterThanOrEqualToConstant: 260),
        ])
        window.contentView = content
        content.layoutSubtreeIfNeeded()
        splitView.setPosition(300, ofDividerAt: 0)
    }
}
