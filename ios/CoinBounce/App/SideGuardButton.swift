import SwiftUI

// MARK: - v14 侧边护栏的入口（推币机里，左下角回大厅按钮的上面）
/// 没开：一个盾牌 + 价格，点了先说明再买。开着：绿色盾牌 + 还剩多久。商品价格没拉到、也没开着的时候不显示
struct SideGuardButton: View {
    @ObservedObject private var store = Store.shared
    @State private var asking = false
    /// 调试：-debugSideGuard 不连商店也显示（截图用）
    private static let forced = ProcessInfo.processInfo.arguments.contains("-debugSideGuard")
    private var price: String? { store.price(Store.sideGuardID) ?? (Self.forced ? "$1.99" : nil) }

    static func clock(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded(.up))
        return s >= 3600 ? String(format: "%d:%02d", s / 3600, s / 60 % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { tl in
            let left = store.sideGuardRemaining(now: tl.date)
            let active = left > 0
            if active || price != nil {
                Button {
                    AudioManager.shared.play(.buttonTap)
                    asking = true
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: active ? "shield.lefthalf.filled" : "shield")
                            .font(.system(size: 17, weight: .black))
                            .foregroundColor(active ? Color(red: 0.4, green: 1, blue: 0.5) : ArtPalette.goldLight)
                            .frame(width: 38, height: 38)
                            .background(Circle().fill(Color.black.opacity(0.62)))
                            .overlay(Circle().stroke(active ? Color.green.opacity(0.9) : Color.arcadeGold.opacity(0.85), lineWidth: 1.5))
                        Text(verbatim: active ? Self.clock(left) : (price ?? ""))
                            .font(.system(size: 11, weight: .black, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(.white)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Capsule().fill(Color.black.opacity(0.62)))
                    }
                }
                .buttonStyle(PressScaleStyle())
                .accessibilityIdentifier("sideGuard")
                .accessibilityLabel(Text("Side Guard"))
            }
        }
        .confirmationDialog(Text("Side Guard"), isPresented: $asking, titleVisibility: .visible) {
            Button {
                Task {
                    if await store.buy(Store.sideGuardID) {
                        AudioManager.shared.play(.winBig)
                        HapticManager.shared.jackpot()
                    }
                }
            } label: {
                let p = price ?? ""
                Text(verbatim: String(localized: "Turn on for 24 hours · \(p)"))
            }
            Button("Not now", role: .cancel) {}
        } message: {
            Text("Normally coins that fall off the left and right sides are lost. With Side Guard on, they count as yours for 24 hours. Buying again adds another 24 hours.")
        }
    }
}
