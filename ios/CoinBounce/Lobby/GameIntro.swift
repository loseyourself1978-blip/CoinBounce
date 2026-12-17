import SwiftUI

// MARK: - v1.2.2 首次进入每个游戏的三行说明：怎么玩、赢什么、金币用在哪
/// 每个游戏只在第一次进入时出现一次（之后在「?」里看完整说明）。
enum GameIntro {
    struct Content: Equatable {
        let title: String
        let how: String
        let win: String
    }

    /// 赢来的金币去哪、能干什么：四个游戏共用一句
    static let use = "Coins you win go to your balance at the top. Spend them in any game in the lobby."

    static func content(for screen: AppRouter.Screen) -> Content? {
        switch screen {
        case .pusher:
            return Content(title: "Coin Pusher",
                           how: "Tap the $ button to drop a coin onto the pusher.",
                           win: "Every coin pushed off the front edge is yours. Slot spins, fruits and the boss fight drop bonus coins.")
        case .pinball:
            // 1.3：四张台；转盘、吞球口、救球柱是新机关，老玩家也再看一次（key 带 v13）
            return Content(title: "3D Pinball",
                           how: "Pick a table. One coin buys one ball. Hold the left or right side of the screen to raise a flipper.",
                           win: "Every 3,000 points pays 1 coin. Roll over the turntable, feed the hungry mouth and knock down all three targets for a 3-ball jackpot.")
        case .slots:
            return Content(title: "Slots",
                           how: "Set your bet and tap SPIN.",
                           win: "Matching symbols from the left reel pay a multiple of your bet. Six coins start Hold & Respin.")
        case .roulette:
            return Content(title: "Roulette",
                           how: "Pick a chip, tap the table to place bets, then tap SPIN.",
                           win: "A single number pays 35 to 1. Red or black pays 1 to 1.")
        case .lobby, .pachinko:
            return nil
        }
    }

    static func key(_ screen: AppRouter.Screen) -> String { screen == .pinball ? "intro.seen.pinball.v13" : "intro.seen.\(screen.rawValue)" }

    /// 自动化、录屏和调试启动时不弹（-showIntro 强制弹）
    static func suppressed(arguments: [String], environment: [String: String]) -> Bool {
        if arguments.contains("-showIntro") { return false }
        if environment["XCTestConfigurationFilePath"] != nil { return true }
        return arguments.contains { $0.hasPrefix("-debug") || $0.hasPrefix("-autoplay") || $0.hasPrefix("-start") || $0.hasSuffix("Demo") }
    }

    static func shouldShow(_ screen: AppRouter.Screen,
                           defaults: UserDefaults = .standard,
                           arguments: [String] = ProcessInfo.processInfo.arguments,
                           environment: [String: String] = ProcessInfo.processInfo.environment) -> Bool {
        guard content(for: screen) != nil, !suppressed(arguments: arguments, environment: environment) else { return false }
        if arguments.contains("-showIntro") { return true }
        return !defaults.bool(forKey: key(screen))
    }

    static func markSeen(_ screen: AppRouter.Screen, defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: key(screen))
    }
}

struct GameIntroCard: View {
    let content: GameIntro.Content
    let onDone: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.62).ignoresSafeArea()
            VStack(spacing: 14) {
                Text(LocalizedStringKey(content.title))
                    .font(.system(size: 24, weight: .black, design: .rounded))
                    .foregroundColor(Color.arcadeGold)
                line("hand.tap.fill", "HOW TO PLAY", content.how)
                line("gift.fill", "WHAT YOU WIN", content.win)
                line("arrow.triangle.2.circlepath", "WHERE COINS GO", GameIntro.use)
                Button {
                    AudioManager.shared.play(.buttonTap)
                    onDone()
                } label: {
                    Text("Got it")
                        .font(.system(size: 18, weight: .black, design: .rounded))
                        .foregroundColor(.black)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Capsule().fill(Color.arcadeGold))
                }
                .accessibilityIdentifier("introDone")
                .padding(.top, 4)
            }
            .padding(20)
            .frame(maxWidth: 340)
            .background(RoundedRectangle(cornerRadius: 22).fill(Color(red: 0.13, green: 0.07, blue: 0.16)))
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(Color.arcadeGold.opacity(0.9), lineWidth: 2))
            .padding(.horizontal, 24)
        }
        .accessibilityIdentifier("gameIntro")
    }

    private func line(_ icon: String, _ label: LocalizedStringKey, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(Color.arcadeGold)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 3) {
                Text(label)
                    .font(.system(size: 11, weight: .heavy, design: .rounded))
                    .foregroundColor(Color.arcadeGold.opacity(0.85))
                Text(LocalizedStringKey(text))
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundColor(.white)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }
}
