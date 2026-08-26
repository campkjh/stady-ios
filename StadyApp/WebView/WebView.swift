import SwiftUI
import WebKit
import KakaoSDKAuth
import KakaoSDKUser
import AuthenticationServices
import StoreKit

// MARK: - Config
// NOTE: The native-login handlers below (kakaoLogin/appleLogin/...) that use these
// constants are NOT used by the stady web — it only calls showNativeLogin (which opens
// NativeLoginView) and requestReview. The real login flow lives in NativeLoginView.swift
// and already targets stady.kr. These are kept pointed at stady.kr for consistency.
private let kAPIBase = "https://stady.kr/api"
private let kWebAppURL = "https://stady.kr"

struct WebView: UIViewRepresentable {
    let url: URL
    @Binding var isLoading: Bool
    @Binding var showLoginSheet: Bool
    var onLoginSuccess: (() -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = WKWebsiteDataStore.default()
        config.preferences.javaScriptCanOpenWindowsAutomatically = true

        config.userContentController.add(context.coordinator, name: "kakaoLogin")
        config.userContentController.add(context.coordinator, name: "naverLogin")
        config.userContentController.add(context.coordinator, name: "appleLogin")
        config.userContentController.add(context.coordinator, name: "googleLogin")
        config.userContentController.add(context.coordinator, name: "showNativeLogin")
        config.userContentController.add(context.coordinator, name: "requestReview")
        config.userContentController.add(context.coordinator, name: "requestRating")
        config.userContentController.add(context.coordinator, name: "iapPurchase")
        config.userContentController.add(context.coordinator, name: "iapRestore")

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148 StadyApp/1.0"

        context.coordinator.webView = webView

        // 인앱결제 결과를 웹의 __STADY_IAP__.onResult 로 전달.
        context.coordinator.storeKit.onResult = { [weak webView] json in
            let js = "window.__STADY_IAP__ && window.__STADY_IAP__.onResult(\(json));"
            DispatchQueue.main.async { webView?.evaluateJavaScript(js, completionHandler: nil) }
        }

        // 캐시는 지우지 않는다. 예전엔 "배포해도 옛 번들이 뜬다"며 매 실행마다 디스크
        // 캐시를 통째로 비우고 .reloadIgnoringLocalCacheData 로 받았는데, 그 탓에 앱을
        // 켤 때마다 JS/CSS 약 750KB(청크 13개)를 처음부터 다시 받아 첫 화면이 느렸다.
        //
        // 지금 서버 헤더를 보면 그럴 이유가 없다:
        //   HTML 문서        cache-control: no-cache, no-store, must-revalidate → 늘 새로 받음
        //   /_next/static/*  cache-control: max-age=31536000, immutable + 파일명에 내용 해시
        // 즉 낡은 번들이 뜰 수 있는 쪽은 서버가 이미 막았고, 캐시해도 되는 쪽은 내용이
        // 바뀌면 파일명이 바뀌어 낡을 수가 없다. 기본 캐시 정책이면 충분하다.
        webView.load(URLRequest(url: url, timeoutInterval: 60))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    // MARK: - Coordinator
    class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler,
                       ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {

        var parent: WebView
        var webView: WKWebView?
        let storeKit = StoreKitManager()

        init(_ parent: WebView) {
            self.parent = parent
        }

        // MARK: - JS Message Handler
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            print("📨 메시지 받음: \(message.name)")
            switch message.name {
            case "kakaoLogin":    handleKakaoLogin()
            case "naverLogin":    handleNaverLogin(body: message.body)
            case "appleLogin":    handleAppleLogin()
            case "googleLogin":   handleGoogleLogin(body: message.body)
            case "showNativeLogin":
                DispatchQueue.main.async { self.parent.showLoginSheet = true }
            case "requestReview":
                requestReview()
            case "requestRating":
                requestRating()
            case "iapPurchase":
                if let dict = message.body as? [String: Any] {
                    let planId = dict["planId"] as? String ?? ""
                    let productId = dict["productId"] as? String ?? ""
                    storeKit.purchase(planId: planId, productId: productId)
                }
            case "iapRestore":
                storeKit.restore()
            default: break
            }
        }

        // MARK: - App Store Review
        // 웹(appReview.ts)에서 window.webkit.messageHandlers.requestReview 호출 시
        // App Store의 "리뷰 작성" 페이지를 외부 App Store 앱으로 연다.
        //
        // 주의: SKStoreReviewController(별점 위젯)는 앱 안에서 별점만 받고 끝나며
        // "리뷰 작성 화면"으로 넘어가지 않는다(애플 기본 동작). 사용자가 실제로
        // 리뷰 글을 쓰게 하려면 ?action=write-review 딥링크를 직접 열어야 한다.
        func requestReview() {
            guard let url = URL(string: "https://apps.apple.com/kr/app/id6761746105?action=write-review") else { return }
            DispatchQueue.main.async {
                UIApplication.shared.open(url)
            }
        }

        // 웹에서 window.webkit.messageHandlers.requestRating 호출 시 StoreKit 별점
        // 팝업(앱 안에서 별점만 받는 위젯)을 띄운다. 홈에서 앱 사용 3분 뒤 1회 노출용.
        // (애플 정책상 표시는 시스템 재량이며 연 3회 등으로 제한됨.)
        func requestRating() {
            DispatchQueue.main.async {
                guard let scene = UIApplication.shared.connectedScenes
                    .first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene else { return }
                SKStoreReviewController.requestReview(in: scene)
            }
        }

        // MARK: - Kakao
        func handleKakaoLogin() {
            print("🔑 카카오 로그인 시작")
            if UserApi.isKakaoTalkLoginAvailable() {
                UserApi.shared.loginWithKakaoTalk { [weak self] oauthToken, error in
                    guard let token = oauthToken, error == nil else {
                        print("❌ 카카오톡 로그인 실패: \(error!)")
                        return
                    }
                    self?.callNativeAPI(
                        endpoint: "/auth/login/kakao/native",
                        body: ["accessToken": token.accessToken]
                    )
                }
            } else {
                UserApi.shared.loginWithKakaoAccount { [weak self] oauthToken, error in
                    guard let token = oauthToken, error == nil else {
                        print("❌ 카카오 계정 로그인 실패: \(error!)")
                        return
                    }
                    self?.callNativeAPI(
                        endpoint: "/auth/login/kakao/native",
                        body: ["accessToken": token.accessToken]
                    )
                }
            }
        }

        // MARK: - Naver (access token passed from web via JS message body)
        func handleNaverLogin(body: Any) {
            guard let dict = body as? [String: Any],
                  let accessToken = dict["accessToken"] as? String else {
                print("❌ 네이버 accessToken 없음")
                return
            }
            callNativeAPI(
                endpoint: "/auth/login/naver/native",
                body: ["accessToken": accessToken]
            )
        }

        // MARK: - Apple
        func handleAppleLogin() {
            print("🔑 애플 로그인 시작")
            let provider = ASAuthorizationAppleIDProvider()
            let request = provider.createRequest()
            request.requestedScopes = [.fullName, .email]
            let controller = ASAuthorizationController(authorizationRequests: [request])
            controller.delegate = self
            controller.presentationContextProvider = self
            controller.performRequests()
        }

        func authorizationController(controller: ASAuthorizationController,
                                     didCompleteWithAuthorization authorization: ASAuthorization) {
            guard let cred = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = cred.identityToken,
                  let identityToken = String(data: tokenData, encoding: .utf8) else {
                print("❌ 애플 토큰 추출 실패")
                return
            }
            let firstName = cred.fullName?.givenName ?? ""
            let lastName  = cred.fullName?.familyName ?? ""
            let fullName  = [firstName, lastName].filter { !$0.isEmpty }.joined(separator: " ")

            var body: [String: Any] = ["identityToken": identityToken]
            if !fullName.isEmpty { body["fullName"] = fullName }

            callNativeAPI(endpoint: "/auth/login/apple", body: body)
        }

        func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
            print("❌ 애플 로그인 실패: \(error)")
        }

        func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
            return webView?.window ?? UIWindow()
        }

        // MARK: - Google (idToken passed from web GIS or Google SDK)
        func handleGoogleLogin(body: Any) {
            guard let dict = body as? [String: Any],
                  let idToken = dict["idToken"] as? String else {
                print("❌ 구글 idToken 없음")
                return
            }
            callNativeAPI(endpoint: "/auth/login/google", body: ["idToken": idToken])
        }

        // MARK: - API Helper
        // LEGACY / UNUSED for stady: this JWT-into-localStorage login flow came from a
        // template. The stady web only calls showNativeLogin (-> NativeLoginView) and
        // requestReview, so callNativeAPI / injectAuthToWeb are never invoked here.
        func callNativeAPI(endpoint: String, body: [String: Any]) {
            guard let url = URL(string: "\(kAPIBase)\(endpoint)") else { return }
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)

            URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
                if let error = error {
                    print("❌ API 호출 실패: \(error)")
                    return
                }
                guard let data = data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let tokens = json["tokens"] as? [String: Any],
                      let accessToken = tokens["accessToken"] as? String,
                      let refreshToken = tokens["refreshToken"] as? String,
                      let user = json["user"] else {
                    print("❌ 응답 파싱 실패: \(String(data: data ?? Data(), encoding: .utf8) ?? "")")
                    return
                }
                let userData = (try? JSONSerialization.data(withJSONObject: user)) ?? Data()
                let userJSON = String(data: userData, encoding: .utf8) ?? "{}"

                print("✅ 로그인 성공")
                self?.injectAuthToWeb(accessToken: accessToken, refreshToken: refreshToken, userJSON: userJSON)
            }.resume()
        }

        // LEGACY / UNUSED for stady (kept from template; not called — see note above).
        func injectAuthToWeb(accessToken: String, refreshToken: String, userJSON: String) {
            let safeAccess  = accessToken.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
            let safeRefresh = refreshToken.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")

            let js = """
            (function() {
              var state = {
                state: {
                  user: \(userJSON),
                  accessToken: "\(safeAccess)",
                  refreshToken: "\(safeRefresh)"
                },
                version: 0
              };
              localStorage.setItem('prettyful-auth', JSON.stringify(state));
              window.location.href = '\(kWebAppURL)/';
            })();
            """

            DispatchQueue.main.async {
                self.webView?.evaluateJavaScript(js) { _, err in
                    if let err = err { print("❌ JS 주입 실패: \(err)") }
                }
                self.parent.onLoginSuccess?()
            }
        }

        // MARK: - WKNavigationDelegate
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            self.webView = webView
            parent.isLoading = false
            print("✅ 페이지 로드 완료: \(webView.url?.absoluteString ?? "")")
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            parent.isLoading = true
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = navigationAction.request.url {
                webView.load(URLRequest(url: url))
            }
            return nil
        }
    }
}
