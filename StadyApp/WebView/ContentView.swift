import SwiftUI

struct ContentView: View {
    @State private var isLoading = true
    @State private var showSplash = true
    @State private var showLoginSheet = false  // ← 추가!
    @AppStorage("isLoggedIn") private var isLoggedIn = false

    var body: some View {
        ZStack {
            // 웹뷰
            WebView(
                url: URL(string: "https://stady.kr/")!,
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
