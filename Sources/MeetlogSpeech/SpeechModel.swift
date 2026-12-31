import Foundation
import Speech

enum SpeechModel {
    private static let locale = Locale(identifier: "en-US")

    static func installIfNeeded() async throws {
        // AssetInventory.status is not .installed until this app reserves the locale, even with the model on the Mac.
        let installedLocales = await SpeechTranscriber.installedLocales
        guard !installedLocales.contains(where: { $0.identifier(.bcp47) == locale.identifier(.bcp47) }) else { return }
        let modules = [makeTranscriber()]
        guard let request = try await AssetInventory.assetInstallationRequest(supporting: modules) else { return }
        try await request.downloadAndInstall()
    }

    static func makeTranscriber() -> SpeechTranscriber {
        SpeechTranscriber(
            locale: locale,
            transcriptionOptions: [],
            reportingOptions: [],
            attributeOptions: []
        )
    }
}
