import Foundation
import SwiftUI
import Combine

// MARK: - Settings ViewModel
@MainActor
final class SettingsViewModel: ObservableObject {
    @Published var settings: AppSettings = AppSettings()
    @Published var destinations: [StreamDestination] = []
    @Published var isSaving: Bool = false
    @Published var saveMessage: String = ""

    init() {
        load()
    }

    func load() {
        settings = UserDefaults.stormCaster.loadSettings()
        destinations = settings.destinations

        // Load stream keys from Keychain (not stored in UserDefaults)
        for i in destinations.indices {
            if let key = KeychainManager.shared.retrieveStreamKey(for: destinations[i].id) {
                destinations[i].streamKey = key
            }
        }
    }

    func save() {
        isSaving = true

        // Store stream keys in Keychain (separate from settings)
        for dest in destinations {
            if !dest.streamKey.isEmpty {
                KeychainManager.shared.storeStreamKey(dest.streamKey, for: dest.id)
            }
        }

        // Save settings without stream keys
        var settingsToSave = settings
        settingsToSave.destinations = destinations.map { dest in
            var d = dest
            d.streamKey = ""  // Don't store keys in UserDefaults
            return d
        }
        settingsToSave.username = InputSanitizer.sanitizeUsername(settings.username)
        settingsToSave.watermarkText = settings.watermarkText.prefix(30).description

        UserDefaults.stormCaster.storeSettings(settingsToSave)
        settings = settingsToSave

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            self.isSaving = false
            self.saveMessage = "Settings saved"
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                self.saveMessage = ""
            }
        }
    }

    func addDestination(_ destination: StreamDestination) {
        var dest = destination
        dest.streamKey = ""  // Always clear key from model; stored in Keychain
        destinations.append(dest)
        save()
    }

    func updateDestination(_ destination: StreamDestination) {
        if let idx = destinations.firstIndex(where: { $0.id == destination.id }) {
            destinations[idx] = destination
        }
        save()
    }

    func removeDestination(_ destination: StreamDestination) {
        destinations.removeAll { $0.id == destination.id }
        KeychainManager.shared.deleteStreamKey(for: destination.id)
        save()
    }

    func toggleDestination(_ id: UUID) {
        if let idx = destinations.firstIndex(where: { $0.id == id }) {
            destinations[idx].isEnabled.toggle()
            save()
        }
    }

    func moveDestination(from source: IndexSet, to destination: Int) {
        destinations.move(fromOffsets: source, toOffset: destination)
        save()
    }

    // MARK: - Validation
    func validateDestination(_ dest: StreamDestination) -> String? {
        switch dest.platform {
        case .rtmp:
            let clean = InputSanitizer.sanitizeRTMPURL(dest.streamURL)
            if clean.isEmpty { return "Invalid RTMP URL. Must start with rtmp:// or rtmps://" }
        case .rtsp:
            let clean = InputSanitizer.sanitizeRTSPURL(dest.streamURL)
            if clean.isEmpty { return "Invalid RTSP URL. Must start with rtsp://" }
        default:
            break
        }
        if dest.streamKey.isEmpty && dest.platform != .rtsp {
            return "Stream key is required"
        }
        return nil
    }
}
