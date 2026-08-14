import SwiftUI

struct ContentView: View {
    @State private var isLoading = true
    @State private var showSplash = true
    @State private var showLoginSheet = false  // ← 추가!
    @AppStorage("isLoggedIn") private var isLoggedIn = false

    // 디버그 빌드는 로컬 개발서버를 로드해 아직 배포 전인 웹 변경(인앱결제 등)을
    // 시뮬레이터에서 확인한다(시뮬레이터는 Mac localhost 로 바로 접근). 릴리즈는 stady.kr.
    private var startURL: URL {
        #if DEBUG
        // 실기기 테스트: 폰이 같은 WiFi로 Mac 개발서버에 닿게 LAN IP 사용.
        // (localhost 는 실기기에선 폰 자신을 가리켜 안 됨.) IP 는 DHCP 로 바뀔 수 있음.
        return URL(string: "http://192.168.219.48:3200/mypage")!
        #else
        return URL(string: "https://stady.kr/")!
        #endif
    }

    var body: some View {
        ZStack {
            // 웹뷰
            WebView(
                url: startURL,
                isLoading: $isLoading,
                showLoginSheet: $showLoginSheet,  // ← 추가!
                onLoginSuccess: {
                    isLoggedIn = true
                }
            )

            // 1️⃣ 스플래시 먼저
            if showSplash {
                ZStack {
                    Color.white.ignoresSafeArea()

                    Image("Splash")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 160)
                }
                .transition(.opacity)
            }

            // 2️⃣ 스플래시 끝난 후에만 로딩 표시
            else if isLoading {
                ZStack {
                    Color.white.ignoresSafeArea()

                    LottieView(filename: "loading")
                        .frame(width: 120, height: 120)
                }
            }
        }
        .sheet(isPresented: $showLoginSheet) {
                  NativeLoginView()
              }
        .preferredColorScheme(.light)
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                withAnimation(.easeOut(duration: 0.3)) {
                    showSplash = false
                }
            }
        }
    }
}
