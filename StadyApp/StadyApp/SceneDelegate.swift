import UIKit
import KakaoSDKAuth

class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(
        _ scene: UIScene,
        openURLContexts URLContexts: Set<UIOpenURLContext>
    ) {
        guard let url = URLContexts.first?.url else { return }
        print("🟣 SCENE OPEN URL:", url.absoluteString)

        if AuthApi.isKakaoTalkLoginUrl(url) {
            print("🟢 카카오 로그인 콜백 처리 완료")
            _ = AuthController.handleOpenUrl(url: url)
        }
    }
}
