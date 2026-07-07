import ReadSourceEngine

#if canImport(UIKit)
import UIKit

@MainActor
public final class ReadIOSOrientationDelegate: NSObject, UIApplicationDelegate {
    public static var orientationMask: UIInterfaceOrientationMask = .allButUpsideDown

    public func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        Self.orientationMask
    }

    public static func apply(readerOrientation: ReaderScreenOrientation) {
        orientationMask = readerOrientation.uiInterfaceOrientationMask
        requestSceneGeometryUpdate()
    }

    public static func reset() {
        orientationMask = .allButUpsideDown
        requestSceneGeometryUpdate()
    }

    private static func requestSceneGeometryUpdate() {
        if #available(iOS 16.0, *) {
            UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .forEach { scene in
                    scene.requestGeometryUpdate(.iOS(interfaceOrientations: orientationMask))
                }
        } else {
            UIViewController.attemptRotationToDeviceOrientation()
        }
    }
}

private extension ReaderScreenOrientation {
    var uiInterfaceOrientationMask: UIInterfaceOrientationMask {
        switch self {
        case .unspecified, .sensor:
            return .allButUpsideDown
        case .portrait:
            return .portrait
        case .landscape:
            return .landscape
        case .reversePortrait:
            return .portraitUpsideDown
        case .reverseLandscape:
            return .landscapeRight
        }
    }
}
#endif
