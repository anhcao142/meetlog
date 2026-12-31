import AppKit
import MeetlogSearch

final class SearchReadingView: NSScrollView {
    // TextKit 2 only estimates the height of text it has not laid out, so it cannot scroll to a word reliably.
    private let textView = NSTextView(usingTextLayoutManager: false)

    init() {
        super.init(frame: .zero)
        textView.isEditable = false
        textView.isVerticallyResizable = true
        textView.autoresizingMask = .width
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.setAccessibilityLabel("Transcript")
        documentView = textView
        hasVerticalScroller = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    func show(_ transcript: MarkedText?) {
        let text = NSMutableAttributedString(
            string: transcript?.text ?? "",
            attributes: [.font: NSFont.systemFont(ofSize: NSFont.systemFontSize), .foregroundColor: NSColor.textColor])
        let marks = transcript?.marks ?? []
        for mark in marks {
            // The highlight color is as bright in dark mode, where the text color is white.
            text.addAttributes(
                [.backgroundColor: NSColor.findHighlightColor, .foregroundColor: NSColor.black], range: mark)
        }
        textView.textStorage?.setAttributedString(text)
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        textView.scrollRangeToVisible(marks.first ?? NSRange(location: 0, length: 0))
    }
}
