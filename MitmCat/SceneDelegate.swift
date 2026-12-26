import UIKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        let root = MainViewController()
        let navigation = UINavigationController(rootViewController: root)
        window.rootViewController = navigation
        window.makeKeyAndVisible()
        self.window = window

        #if targetEnvironment(simulator)
        // 仅模拟器截图验证用：MITMCAT_FORCE_LANDSCAPE=1 时把场景转为横屏（真机不编译此段）
        if ProcessInfo.processInfo.environment["MITMCAT_FORCE_LANDSCAPE"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                windowScene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight)) { error in
                    NSLog("[sim] requestGeometryUpdate (willConnect) failed: \(error.localizedDescription)")
                }
            }
        }
        #endif
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        #if targetEnvironment(simulator)
        guard ProcessInfo.processInfo.environment["MITMCAT_FORCE_LANDSCAPE"] == "1",
              let windowScene = scene as? UIWindowScene else { return }
        windowScene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight)) { error in
            NSLog("[sim] requestGeometryUpdate (didBecomeActive) failed: \(error.localizedDescription)")
        }
        #endif
    }
}
