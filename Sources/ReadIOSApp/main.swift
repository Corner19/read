import ReadAppShell
import SwiftUI

@main
struct ReadIOSApp: App {
    #if canImport(UIKit)
    @UIApplicationDelegateAdaptor(ReadIOSOrientationDelegate.self) private var orientationDelegate
    #endif

    private let bootstrap: ReadAppBootstrap

    init() {
        self.bootstrap = .appSupportStore()
    }

    var body: some Scene {
        WindowGroup {
            ReadAppBootstrapView(bootstrap: bootstrap)
        }
    }
}
