import UIKit

class SceneDelegate: UIResponder, UIWindowSceneDelegate {

    var window: UIWindow?

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }

        let window = UIWindow(windowScene: windowScene)
        let loginVC = LoginViewController()
        window.rootViewController = loginVC
        window.makeKeyAndVisible()
        self.window = window
    }

    /// 로그인 성공 후 MainViewController로 전환
    func switchToMain(tokenData: String?) {
        guard let window = window else { return }
        let mainVC = MainViewController()
        mainVC.tokenData = tokenData
        window.rootViewController = mainVC
    }

    /// 로그아웃 시 LoginViewController로 전환
    func switchToLogin() {
        guard let window = window else { return }
        let loginVC = LoginViewController()
        window.rootViewController = loginVC
    }
}
