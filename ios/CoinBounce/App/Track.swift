import Foundation
import FirebaseCore
import FirebaseAnalytics

/// v1.2.1 统计（Firebase Analytics 的 Core 产品 FirebaseAnalyticsCore：不含 IDFA 模块，Firebase 不读广告标识符；AdMob 仍按 ATT 授权自己用）。
/// first_open、session_start、留存是 Firebase 自带的；这里只补付费和玩法漏斗。
/// 这些情况下不发：包里没有 GoogleService-Info.plist、单元测试、Debug 构建（除非带 -trackauto）、自动化参数。
enum Track {
    private(set) static var enabled = false

    /// 这次启动绝不能发统计时返回 true
    static func isAutomated(_ args: [String] = ProcessInfo.processInfo.arguments,
                            env: [String: String] = ProcessInfo.processInfo.environment,
                            debugBuild: Bool = Track.isDebugBuild) -> Bool {
        if env["XCTestConfigurationFilePath"] != nil { return true }
        if debugBuild { return !args.contains("-trackauto") }   // 调试版默认不发，免得自己测试污染数据
        return args.contains { $0.hasPrefix("-autoplay") || $0.hasPrefix("-debug") || $0.hasSuffix("Demo") }
    }

    static var isDebugBuild: Bool {
        #if DEBUG
        return true
        #else
        return false
        #endif
    }

    /// 启动时调一次
    static func configure() {
        guard !isAutomated() else { return }
        guard Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil else {
            print("ANALYTICS off: no GoogleService-Info.plist in the bundle"); return
        }
        FirebaseApp.configure()
        enabled = true
    }

    static func log(_ name: String, _ p: [String: Any] = [:]) {
        guard enabled else { return }
        Analytics.logEvent(name, parameters: p.isEmpty ? nil : p)
    }

    // MARK: 事件
    /// 从大厅进了哪个游戏：pusher / roulette / pinball / slots / pachinko
    static func gameOpen(_ game: String) { log("game_open", ["game": game]) }
    /// 新购买（不含恢复购买）；product 去掉前缀：coins500 / piggybreak / sideguard / premium
    static func iapPurchase(_ productID: String) { log("iap_purchase", ["product": shortProduct(productID)]) }
    /// 看完激励广告拿到奖励；place：pusher（台面上）/ lobby（大厅和其他游戏）
    static func adRewardedWatch(_ place: String) { log("ad_rewarded_watch", ["placement": place]) }
    /// 从 App Store 活动卡片等链接进来
    static func deepLink(_ target: String) { log("deep_link_open", ["target": target]) }

    static func shortProduct(_ id: String) -> String { id.components(separatedBy: ".").last ?? id }
}
