import SwiftUI

// MARK: - v14 补币包的入口：金币快用完时，从屏幕顶上滑下来一个按钮（所有游戏画面和大厅都有）
/// 什么时候出现（纯逻辑，测试直接调）：金币低于 showBelow 出现；回到 hideAt 以上、买了、或者玩家点了关闭，就收起。
/// 关掉以后要等金币先回到 hideAt 以上、再掉下来，才会再出现（不会一直缠着人）
struct CoinPackOfferState: Equatable {
    static let showBelow = 10, hideAt = 30
    private(set) var visible = false
    private var dismissed = false

    mutating func update(coins: Int, available: Bool) {
        if coins >= Self.hideAt { visible = false; dismissed = false; return }
        if !available { visible = false; return }
        if coins < Self.showBelow, !dismissed { visible = true }
    }
    mutating func dismiss() { visible = false; dismissed = true }
}

struct CoinPackBanner: View {
    @ObservedObject private var store = Store.shared
    @ObservedObject private var gameState = GameState.shared
    @State private var offer = CoinPackOfferState()
    @State private var pulse = false
    /// 调试：-debugCoinPack 不连商店也显示（截图用）
    private static let forced = ProcessInfo.processInfo.arguments.contains("-debugCoinPack")
    private var price: String? { store.price(Store.coinsID) ?? (Self.forced ? "$0.99" : nil) }

    var body: some View {
        VStack {
            if offer.visible, let price {
                HStack(spacing: 6) {
                    Button {
                        AudioManager.shared.play(.buttonTap)
                        Task {
                            if await store.buy(Store.coinsID) {
                                AudioManager.shared.play(.winBig)
                                HapticManager.shared.jackpot()
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            ArtCoin(size: 24)
                            Text(verbatim: "+\(Store.coinPackAmount)")
                                .font(.system(size: 20, weight: .black, design: .rounded))
                            Text(verbatim: price)
                                .font(.system(size: 15, weight: .heavy, design: .rounded))
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(Capsule().fill(Color.black.opacity(0.35)))
                        }
                        .foregroundColor(Color(red: 0.3, green: 0.1, blue: 0))
                        .padding(.leading, 12).padding(.trailing, 8).padding(.vertical, 8)
                        .background(GoldGloss(shape: Capsule()))
                        .overlay(Capsule().stroke(ArtPalette.outline, lineWidth: 1.5))
                        .scaleEffect(pulse ? 1.04 : 0.98)
                    }
                    .buttonStyle(PressScaleStyle())
                    .disabled(store.busy)
                    .accessibilityIdentifier("coinPackOffer")
                    .accessibilityLabel(Text("Buy \(Store.coinPackAmount) coins"))
                    Button {
                        withAnimation(.easeOut(duration: 0.2)) { offer.dismiss() }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .black))
                            .foregroundColor(.white)
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(Color.black.opacity(0.6)))
                    }
                    .accessibilityLabel(Text("Not now"))
                }
                .shadow(color: .black.opacity(0.5), radius: 6, y: 3)
                .padding(.top, 86)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
        .onAppear {
            refresh()
            withAnimation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true)) { pulse = true }
        }
        .onChange(of: gameState.availableCoins) { _ in refresh() }
        .onChange(of: store.products.count) { _ in refresh() }
    }

    private func refresh() {
        var next = offer
        next.update(coins: gameState.availableCoins, available: price != nil)
        if next != offer { withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) { offer = next } }
    }
}
