import StoreKit
import SwiftUI

/// 개발자 응원하기(팁). 소모성 상품 셋, 작은 것부터. 아무 기능도 열지 않는다.
/// App Store 결제만 쓴다 — 서버도 iCloud 도 쓰지 않아 개인정보 안내가 그대로다.
@MainActor
final class TipJar: ObservableObject {
    static let shared = TipJar()
    static let productIDs = ["small", "medium", "large"].map { "com.leeo.MicControl.tip.\($0)" }

    @Published private(set) var products: [Product] = []
    @Published private(set) var thanked = false
    private var updates: Task<Void, Never>?

    /// 앱을 열 때 한 번: 상품을 불러오고, 승인 대기 뒤에 온 팁과 닫지 못한 팁을 마저 닫는다.
    func start() async {
        if updates == nil {
            updates = Task { for await result in Transaction.updates { await finish(result) } }
            for await result in Transaction.unfinished { await finish(result) }
        }
        if products.isEmpty {
            products = ((try? await Product.products(for: Self.productIDs)) ?? []).sorted { $0.price < $1.price }
        }
    }

    func send(_ product: Product) async {
        if case .success(let result) = try? await product.purchase() { await finish(result) }
    }

    private func finish(_ result: VerificationResult<StoreKit.Transaction>) async {
        guard case .verified(let tip) = result, Self.productIDs.contains(tip.productID) else { return }
        if tip.revocationDate == nil { thanked = true }
        await tip.finish()
    }
}

/// 누르면 세 금액이 펼쳐지는 한 줄. 파는 상품이 없으면 보이지 않는다.
struct TipMenu: View {
    @ObservedObject private var tips = TipJar.shared

    var body: some View {
        if !tips.products.isEmpty {
            Menu {
                ForEach(tips.products) { product in
                    Button("\(product.displayName) · \(product.displayPrice)") { Task { await tips.send(product) } }
                }
            } label: {
                Label(tips.thanked ? "Thank you" : "Tip the developer", systemImage: "heart")
            }
        }
    }
}
