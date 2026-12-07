import SwiftUI

@main
struct VORecorderApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = RecorderModel()

    var body: some Scene {
        Window("VO Recorder", id: "main") {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 560, minHeight: 520)
        }
        .defaultSize(width: 640, height: 660)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
