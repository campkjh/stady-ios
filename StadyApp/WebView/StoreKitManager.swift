import Foundation
import StoreKit

/// StoreKit2 구독 결제 매니저.
///
/// 웹(useIap)이 window.webkit.messageHandlers.iapPurchase 를 호출하면 결제 시트를
/// 띄우고, 결과(transactionId 등)를 [onResult] JSON 으로 웹에 돌려준다. 웹은 그
/// transactionId 를 /api/iap/apple/verify 로 보내고, **서버가 App Store Server API 로
/// 재검증**한 뒤에만 구독권을 지급한다(클라 영수증은 신뢰하지 않음).
///
/// onResult JSON 계약: { ok, platform:"apple", planId?, productId?, transactionId?, environment?, error? }
///  - error == "cancelled" 는 사용자가 결제 시트를 닫은 경우(웹에서 조용히 무시).
final class StoreKitManager {

    /// 결과 JSON 을 웹으로 전달하는 클로저 (WebView.evaluateJavaScript).
    var onResult: ((String) -> Void)?

    /// planId/productId 로 구독 결제 시트를 띄운다.
    func purchase(planId: String, productId: String) {
        Task {
            do {
                let products = try await Product.products(for: [productId])
                guard let product = products.first else {
                    deliver(ok: false, planId: planId, productId: productId,
                            error: "상품 정보를 불러오지 못했어요. (App Store Connect 등록 확인)")
                    return
                }
                let result = try await product.purchase()
                switch result {
                case .success(let verification):
                    switch verification {
                    case .verified(let transaction):
                        deliver(ok: true, planId: planId, productId: transaction.productID,
                                transactionId: String(transaction.id),
                                environment: environmentString(transaction))
                        // 서버 검증이 최종 지급 기준. 여기서 finish 해 큐에서 제거한다.
                        await transaction.finish()
                    case .unverified(_, let error):
                        deliver(ok: false, planId: planId, productId: productId,
                                error: "결제 검증에 실패했어요: \(error.localizedDescription)")
                    }
                case .userCancelled:
                    deliver(ok: false, planId: planId, productId: productId, error: "cancelled")
                case .pending:
                    deliver(ok: false, planId: planId, productId: productId,
                            error: "결제가 대기 중이에요. 승인 후 다시 확인해 주세요.")
                @unknown default:
                    deliver(ok: false, planId: planId, productId: productId,
                            error: "알 수 없는 결제 상태예요.")
                }
            } catch {
                deliver(ok: false, planId: planId, productId: productId,
                        error: error.localizedDescription)
            }
        }
    }

    /// 기존 구독 복원 — 현재 유효한 자동갱신 구독을 서버 재검증하도록 돌려준다.
    func restore() {
        Task {
            for await result in Transaction.currentEntitlements {
                if case .verified(let transaction) = result,
                   transaction.productType == .autoRenewable {
                    deliver(ok: true, planId: "", productId: transaction.productID,
                            transactionId: String(transaction.id),
                            environment: environmentString(transaction))
                    return
                }
            }
            deliver(ok: false, planId: "", productId: "", error: "복원할 구독이 없어요.")
        }
    }

    private func environmentString(_ transaction: Transaction) -> String {
        // 배포 타깃 iOS 16 — Transaction.environment 사용 가능.
        transaction.environment == .production ? "Production" : "Sandbox"
    }

    private func deliver(ok: Bool, planId: String, productId: String,
                         transactionId: String? = nil, environment: String? = nil,
                         error: String? = nil) {
        var obj: [String: Any] = ["ok": ok, "platform": "apple"]
        if !planId.isEmpty { obj["planId"] = planId }
        if !productId.isEmpty { obj["productId"] = productId }
        if let transactionId { obj["transactionId"] = transactionId }
        if let environment { obj["environment"] = environment }
        if let error { obj["error"] = error }

        let data = (try? JSONSerialization.data(withJSONObject: obj)) ?? Data()
        let json = String(data: data, encoding: .utf8) ?? "{}"
        DispatchQueue.main.async { [weak self] in
            self?.onResult?(json)
        }
    }
}
