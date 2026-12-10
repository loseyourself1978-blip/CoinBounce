import SwiftUI
import UIKit

/// v11.5：游戏画面显示且 App 在前台时屏幕常亮（不自动锁屏）；进后台或游戏画面消失时恢复系统设置
enum ScreenAwake {
    private(set) static var gameVisible = false
    private(set) static var appActive = true
    static func setGameVisible(_ v: Bool) { gameVisible = v; apply() }
    static func setAppActive(_ v: Bool) { appActive = v; apply() }
    static var shouldKeepAwake: Bool { gameVisible && appActive }
    private static func apply() { UIApplication.shared.isIdleTimerDisabled = shouldKeepAwake }
}

@main
struct CoinBounceApp: App {
    @Environment(\.scenePhase) private var scenePhase

    init() { Track.configure() }   // v1.2.1 统计：测试、调试版和没有配置文件时自动关闭

    var body: some Scene {
        WindowGroup {
            RootView()   // v12.1：先到大厅，再进推币机 / 轮盘
                .statusBarHidden(true)   // v11.4 参考隐藏状态栏，JACKPOT 牌从屏幕最顶端开始
                .task {
                    // v14 内购：监听交易、拉商品；GameState 通过这个闭包知道是不是 VIP（测试宿主里不连商店）
                    guard NSClassFromString("XCTestCase") == nil else { return }
                    // 自动化截图（-debugNoAds）时也不连：模拟器没登录 Apple 账户，一连商店系统就弹「登录 Apple 账户」挡住画面
                    guard !ProcessInfo.processInfo.arguments.contains("-debugNoAds") else { return }
                    Store.shared.start()
                    GameState.shared.isVIP = { Store.shared.isVIP }
                }
        }
        .onChange(of: scenePhase) { phase in
            ScreenAwake.setAppActive(phase == .active)
            if phase != .active { GameState.shared.saveNow() }
            if phase == .active { AudioManager.shared.updateMusic() }
        }
    }
}
