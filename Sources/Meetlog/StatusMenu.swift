import AppKit

@MainActor
final class StatusMenu {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let statusLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let stopItem = NSMenuItem(
        title: "Stop Recording", action: #selector(AppDelegate.stopRecording), keyEquivalent: "")
    private let liveItem = NSMenuItem(
        title: "Show Live Transcript", action: #selector(AppDelegate.showLiveTranscript), keyEquivalent: "")
    private let idleImage = StatusMenu.templateImage("menubar-idle", description: "Meetlog")
    private let recordingImage = StatusMenu.templateImage("menubar-recording", description: "Meetlog, recording")

    init(target: AppDelegate) {
        let searchItem = NSMenuItem(
            title: "Search Transcripts…", action: #selector(AppDelegate.searchTranscripts), keyEquivalent: "f")
        let folderItem = NSMenuItem(
            title: "Open Transcripts Folder", action: #selector(AppDelegate.openTranscriptsFolder), keyEquivalent: "")
        for item in [stopItem, liveItem, searchItem, folderItem] {
            item.target = target
        }
        statusLine.isEnabled = false

        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = target
        menu.items = [
            statusLine,
            stopItem,
            liveItem,
            searchItem,
            folderItem,
            .separator(),
            NSMenuItem(title: "Quit Meetlog", action: #selector(NSApplication.terminate), keyEquivalent: "q"),
        ]
        statusItem.menu = menu
    }

    func show(status: String, isRecording: Bool) {
        statusLine.title = status
        stopItem.isEnabled = isRecording
        liveItem.isEnabled = isRecording
        statusItem.button?.image = isRecording ? recordingImage : idleImage
    }

    private static func templateImage(_ name: String, description: String) -> NSImage? {
        let image = NSImage(named: name)
        image?.isTemplate = true
        image?.accessibilityDescription = description
        return image
    }
}
