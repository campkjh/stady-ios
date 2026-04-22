import SwiftUI
import AuthenticationServices
import WebKit
import KakaoSDKUser
import KakaoSDKAuth

struct NativeLoginView: View {
    @Environment(\.dismiss) var dismiss
    @State private var isLoading = false
    @State private var appleCoordinator: AppleSignInCoordinator?
    
    var body: some View {
        ZStack {
            Color.white.ignoresSafeArea()
            
            VStack(spacing: 24) {
                Spacer()
                
                // Logo/Icon
                Image(systemName: "graduationcap.fill")
                    .font(.system(size: 64))
                    .foregroundColor(.blue)
                
                Text("스타디")
                    .font(.system(size: 28, weight: .bold))
                
                Text("학습의 시작, 스타디와 함께!")
                    .font(.system(size: 14))
                    .foregroundColor(.gray)
                
                Spacer()
                    .frame(maxHeight: 60)
                
                VStack(spacing: 12) {
                    // Kakao Login Button
                    Button {
                        handleKakaoLogin()
                    } label: {
                        HStack(spacing: 8) {
                            Image("KakaoLogo")
                                .resizable()
                                .scaledToFit()
                                .frame(width: 20, height: 20)
                            Text("카카오로 시작하기")
                                .fontWeight(.bold)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(Color("FFC84D"))
                        .foregroundColor(Color("3E1918"))
                        .cornerRadius(14)
                    }
                    
                    // Apple Login Button
                    Button {
                        handleAppleLogin()
                    } label: {
                        HStack(spacing: 8) {
                            Image("AppleLogo")
                                .resizable()
                                .scaledToFit()
                                .frame(width: 18, height: 22)
                            Text("Apple로 시작하기")
                                .fontWeight(.bold)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(Color("292A2E"))
                        .foregroundColor(.white)
                        .cornerRadius(14)
                    }
                }
                .padding(.horizontal, 40)
                .padding(.bottom, 80)
            }
            
            if isLoading {
                ProgressView()
                    .scaleEffect(1.5)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.black.opacity(0.2))
            }
        }
    }
    
    func handleKakaoLogin() {
        isLoading = true
        
        if UserApi.isKakaoTalkLoginAvailable() {
            UserApi.shared.loginWithKakaoTalk { _, error in
                if error == nil {
                    self.fetchKakaoUser()
                } else {
                    print("❌ 카카오톡 로그인 실패: \(error!)")
                    self.isLoading = false
                }
            }
        } else {
            UserApi.shared.loginWithKakaoAccount { _, error in
                if error == nil {
                    self.fetchKakaoUser()
                } else {
                    print("❌ 카카오 계정 로그인 실패: \(error!)")
                    self.isLoading = false
                }
            }
        }
    }
    
    func fetchKakaoUser() {
        UserApi.shared.me { user, error in
            guard let user = user, error == nil else {
                print("❌ 카카오 유저 정보 실패: \(error!)")
                self.isLoading = false
                return
            }

            let kakaoId = String(user.id ?? 0)
            let email = user.kakaoAccount?.email ?? "kakao_\(kakaoId)@stady.app"
            let nickname = user.properties?["nickname"] ?? "사용자"

            print("✅ 카카오 유저 정보: \(email)")

            DispatchQueue.main.async {
                let encodedEmail = email.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
                let encodedNickname = nickname.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
                let urlString = "https://stady.kr/api/auth/kakao/app?email=\(encodedEmail)&kakao_id=\(kakaoId)&nickname=\(encodedNickname)"
                
                if let webView = self.findWebView(), let url = URL(string: urlString) {
                    webView.load(URLRequest(url: url))
                    self.isLoading = false
                    self.dismiss()
                }
            }
        }
    }
    
    func handleAppleLogin() {
        print("🍎 애플 로그인 시작")
        isLoading = true
        
        let coordinator = AppleSignInCoordinator { result in
            print("🍎 애플 콜백 받음")
            
            DispatchQueue.main.async {
                self.isLoading = false
                
                switch result {
                case .success(let (identityToken, email, firstName, lastName)):
                    print("✅ 애플 성공 - Email: \(email)")
                    
                    let encodedToken = identityToken.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
                    let encodedEmail = email.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
                    let urlString = "https://stady.kr/api/auth/apple/app?identity_token=\(encodedToken)&email=\(encodedEmail)&first_name=\(firstName)&last_name=\(lastName)"
                    
                    print("🔗 URL: \(urlString.prefix(80))...")
                    
                    if let webView = self.findWebView(), let url = URL(string: urlString) {
                        print("✅ WebView 이동")
                        webView.load(URLRequest(url: url))
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                            self.dismiss()
                        }
                    } else {
                        print("❌ WebView 없음")
                    }
                    
                case .failure(let error):
                    print("❌ 실패: \(error.localizedDescription)")
                }
                
                self.appleCoordinator = nil
            }
        }
        
        self.appleCoordinator = coordinator
        coordinator.signInWithApple()
    }
    
    func findWebView() -> WKWebView? {
        guard let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let window = windowScene.windows.first else {
            return nil
        }
        return findWebViewInView(window)
    }
    
    func findWebViewInView(_ view: UIView) -> WKWebView? {
        if let webView = view as? WKWebView {
            return webView
        }
        for subview in view.subviews {
            if let webView = findWebViewInView(subview) {
                return webView
            }
        }
        return nil
    }
}

// MARK: - Apple Sign In Coordinator
class AppleSignInCoordinator: NSObject, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    
    private var completion: (Result<(String, String, String, String), Error>) -> Void
    
    init(completion: @escaping (Result<(String, String, String, String), Error>) -> Void) {
        self.completion = completion
        super.init()
    }
    
    func signInWithApple() {
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = [.fullName, .email]
        
        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate = self
        controller.presentationContextProvider = self
        controller.performRequests()
    }
    
    func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
              let identityTokenData = credential.identityToken,
              let identityToken = String(data: identityTokenData, encoding: .utf8) else {
            completion(.failure(NSError(domain: "AppleSignIn", code: -1, userInfo: [NSLocalizedDescriptionKey: "Failed to get identity token"])))
            return
        }
        
        let firstName = credential.fullName?.givenName ?? ""
        let lastName = credential.fullName?.familyName ?? ""
        let email = credential.email ?? "apple_\(credential.user)@stady.app"
        
        completion(.success((identityToken, email, firstName, lastName)))
    }
    
    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        completion(.failure(error))
    }
    
    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        guard let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let window = windowScene.windows.first else {
            return UIWindow()
        }
        return window
    }
}

// MARK: - Color Extension
extension Color {
    init(_ hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 3:
            (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6:
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8:
            (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (255, 0, 0, 0)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: Double(a) / 255
        )
    }
}
