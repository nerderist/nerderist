import SwiftUI

@main
struct StormCasterApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    @StateObject private var streamVM  = StreamViewModel()
    @StateObject private var cameraVM  = CameraViewModel()
    @StateObject private var settingsVM = SettingsViewModel()

    init() {
        // Force landscape-only orientation
        UIDevice.current.setValue(UIInterfaceOrientation.landscapeRight.rawValue, forKey: "orientation")
    }

    var body: some Scene {
        WindowGroup {
            MainStreamView()
                .environmentObject(streamVM)
                .environmentObject(cameraVM)
                .environmentObject(settingsVM)
                .preferredColorScheme(.dark)
                .statusBarHidden(true)
        }
    }
}
