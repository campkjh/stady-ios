import SwiftUI
import KakaoSDKCommon
import KakaoSDKAuth

@main
struct StadyAppApp: App {
    
    init() {
        KakaoSDK.initSDK(appKey: "df2af4aa578aaca7fcd5afca3ac8861b")
    }
    
    var body: some Scene {
        WindowGroup {
            ContentView() // AppRootView 대신 바로 ContentView
                .onOpenURL { url in
                    if AuthApi.isKakaoTalkLoginUrl(url) {
                        _ = AuthController.handleOpenUrl(url: url)
                    }
                }
        }
    }
}
