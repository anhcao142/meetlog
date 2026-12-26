import AppKit

final class TranscriptView: NSScrollView {
    // TextKit 2 only estimates the height of text it has not laid out, so "at the end" cannot be told reliably there.
    private let textView = NSTextView(usingTextLayoutManager: false)
    private var shownText = ""

    init() {
        super.init(frame: .zero)
        textView.isEditable = false
        textView.isVerticallyResizable = true
        textView.autoresizingMask = .width
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true
        textView.textContainerInset = NSSize(width: 8, height: 8)
        documentView = textView
        hasVerticalScroller = true
        show("")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    /// Updates the displayed transcript by replacing only the changed end so the user's selection stays
    /// intact while text grows, and keeps scrolling to the bottom when already there.
    func show(_ transcript: String) {
        let text = transcript.isEmpty ? "Listening…" : transcript
        guard text != shownText, let storage = textView.textStorage else { return }
        let wasAtEnd = isAtEnd
        let commonLength = Self.commonLength(shownText, text)
        let changedRange = NSRange(location: commonLength, length: storage.length - commonLength)
        let newEnd = NSAttributedString(
            string: (text as NSString).substring(from: commonLength),
            attributes: [.font: NSFont.systemFont(ofSize: NSFont.systemFontSize), .foregroundColor: NSColor.textColor])
        storage.replaceCharacters(in: changedRange, with: newEnd)
        shownText = text
        if wasAtEnd {
            textView.scrollRangeToVisible(NSRange(location: storage.length, length: 0))
        }
    }

    private var isAtEnd: Bool {
        let hiddenHeight = textView.frame.maxY - documentVisibleRect.maxY
        return hiddenHeight < NSFont.systemFontSize * 2
    }

    private static func commonLength(_ shown: String, _ text: String) -> Int {
        var length = 0
        for (shownScalar, scalar) in zip(shown.unicodeScalars, text.unicodeScalars) {
            guard shownScalar == scalar else { break }
            length += UTF16.width(scalar)
        }
        return length
    }
}
