import SwiftUI

// MARK: - v12.1 根画面：大厅在最上面，游戏在下面
struct RootView: View {
    @StateObject private var router = AppRouter()
    @State private var intro: AppRouter.Screen?

    private func offerIntro(_ screen: AppRouter.Screen) {
        intro = GameIntro.shouldShow(screen) ? screen : nil
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
                .onOpenURL { url in
                    // v1.2.1：App Store 活动卡片等链接（coinwarrior://…）
                    guard let target = DeepLink.screen(for: url), AppRouter.isAvailable(target) else { return }
                    Track.deepLink(target.rawValue)
                    router.open(target)
                }
            if router.pusherMounted {
                CoinPusherView()
                    .opacity(router.screen == .pusher ? 1 : 0)
                    .allowsHitTesting(router.screen == .pusher)
                    .accessibilityHidden(router.screen != .pusher)
            }
            if router.screen == .pusher {
                // 回大厅：左下角，金色面板左边的空位
                VStack {
                    Spacer()
                    HStack {
                        VStack(spacing: 10) {
                            SideGuardButton()       // v14 侧边护栏（没开也没拉到价格时不显示）
                            LobbyBackButton { router.backToLobby() }
                        }
                        .padding(.leading, 10)
                        .padding(.bottom, 14)
                        Spacer()
                    }
                }
                .transition(.opacity)
            }
            if router.screen == .lobby {
                LobbyView(router: router)
                    .transition(.opacity)
                    .zIndex(1)   // 转场时大厅在最上面淡出
            }
            if router.screen == .roulette {
                RouletteView(onExit: { router.backToLobby() })
                    .transition(.opacity)
            }
            if router.screen == .slots {
                SlotsHallView(onExit: { router.backToLobby() })
                    .transition(.opacity)
            }
            if router.screen == .pinball {
                // v14：新的立体弹珠台顶替旧台（旧台调试参数 -pinballOld 还能进）
                if ProcessInfo.processInfo.arguments.contains("-pinballOld") {
                    PinballView(onExit: { router.backToLobby() })
                        .transition(.opacity)
                } else {
                    PinballHallView(onExit: { router.backToLobby() })
                        .transition(.opacity)
                }
            }
            if router.screen == .pachinko {
                // 进场不淡入：直接出现在大厅下面，由大厅在上面淡出。建这个画面会卡主线程约 0.15 秒，
                // 两边同时淡入淡出的话卡完时大厅已经淡没了、弹子机还没淡出来，中间会露出几帧黑底
                PachinkoView(onExit: { router.backToLobby() })
                    .transition(.asymmetric(insertion: .identity, removal: .opacity))
            }
            // v14 补币包：金币快用完时从顶上滑下来（盖在所有画面上面，只有按钮本身接触摸）
            CoinPackBanner()
                .zIndex(5)
            // v1.2.2 第一次进每个游戏：怎么玩、赢什么、金币用在哪
            if let shown = intro, shown == router.screen, let content = GameIntro.content(for: shown) {
                GameIntroCard(content: content) {
                    GameIntro.markSeen(shown)
                    intro = nil
                }
                .transition(.opacity)
                .zIndex(6)
            }
        }
        .onAppear { offerIntro(router.screen) }
        .onChange(of: router.screen) { offerIntro($0) }
        .animation(.easeInOut(duration: 0.25), value: intro)
        .animation(.easeInOut(duration: 0.25), value: router.screen)
    }
}

/// 回大厅的小圆按钮（每个游戏里都有）
struct LobbyBackButton: View {
    let action: () -> Void
    var body: some View {
        Button {
            AudioManager.shared.play(.buttonTap)
            action()
        } label: {
            Image(systemName: "door.left.hand.open")
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(.white)
                .frame(width: 36, height: 36)
                .background(Circle().fill(Color.black.opacity(0.6)))
                .overlay(Circle().stroke(Color.arcadeGold.opacity(0.85), lineWidth: 1.5))
        }
        .accessibilityIdentifier("backToLobby")
        .accessibilityLabel(Text("Back to lobby"))
    }
}
