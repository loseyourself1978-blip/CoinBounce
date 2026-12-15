import AppTrackingTransparency
import Combine
import GoogleMobileAds
import UIKit
import UserMessagingPlatform

// MARK: - 激励广告接口（GameState 依赖它，测试里可替换）
protocol RewardedAdPresenting: AnyObject {
    /// 当前构建有可用的广告单元（Release 未配置正式单元时为 false，领币按钮隐藏）
    var adsEnabled: Bool { get }
    var isAdReady: Bool { get }
    /// 展示激励广告；只有用户完整看完、SDK 回调发放奖励时才调用 onReward
    func showRewardedAd(onReward: @escaping () -> Void)
}

// MARK: - AdMob 激励广告
// 启动流程：UMP 同意 → 按需请求 ATT → 初始化 SDK → 预加载激励广告。
final class AdsManager: NSObject, ObservableObject, RewardedAdPresenting, FullScreenContentDelegate {
    static let shared = AdsManager()

    @Published private(set) var isAdReady = false
    @Published private(set) var isLoading = false
    @Published private(set) var privacyOptionsRequired = false

    private var rewardedAd: RewardedAd?

    var adsEnabled: Bool { AppConfig.rewardedAdUnitID != nil }
    private var hasStarted = false
    private var sdkStarted = false

    // MARK: 启动
    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        #if DEBUG
        // 自动化截图：-debugNoAds 完全不启动广告 SDK（正式 App ID 下 SDK 可能自带同意/跟踪弹窗，会挡住画面）
        if ProcessInfo.processInfo.arguments.contains("-debugNoAds") { return }
        // 自动化截图：跳过同意表单和 ATT，直接验证广告加载与发奖
        if ProcessInfo.processInfo.arguments.contains("-debugSkipConsent") {
            sdkStarted = true
            Self.configureRequests()
            MobileAds.shared.start { [weak self] _ in
                Self.log("SDK started (consent skipped for debug)")
                self?.loadRewardedAd()
            }
            return
        }
        #endif
        let parameters = RequestParameters()
        #if DEBUG
        // 验证用：-debugUMPEEA 把地区模拟成欧洲经济区，检查同意表单会不会弹出（模拟器自动算测试设备）
        if ProcessInfo.processInfo.arguments.contains("-debugUMPEEA") {
            let debug = DebugSettings()
            debug.geography = .EEA
            parameters.debugSettings = debug
            ConsentInformation.shared.reset()
        }
        #endif
        ConsentInformation.shared.requestConsentInfoUpdate(with: parameters) { [weak self] error in
            if let error { Self.log("consent info update failed: \(error.localizedDescription)") }
            Task { @MainActor in
                Self.log("consent status=\(ConsentInformation.shared.consentStatus.rawValue) formAvailable=\(ConsentInformation.shared.formStatus.rawValue) canRequestAds=\(ConsentInformation.shared.canRequestAds)")
                ConsentForm.loadAndPresentIfRequired(from: Self.topViewController()) { [weak self] formError in
                    if let formError { Self.log("consent form failed: \(formError.localizedDescription)") }
                    self?.updatePrivacyOptionsRequirement()
                    self?.startSDKIfAllowed()
                }
            }
        }
        // 之前已同意过：不必等本次同意信息更新完成。
        // 1.2.3：系统跟踪授权还没问过时不走这条近路，让上面的同意流程先显示说明弹窗（IDFA explainer），再弹系统授权
        if ATTrackingManager.trackingAuthorizationStatus != .notDetermined { startSDKIfAllowed() }
    }

    private func startSDKIfAllowed() {
        guard ConsentInformation.shared.canRequestAds, !sdkStarted else { return }
        sdkStarted = true
        requestTrackingIfNeeded { [weak self] in
            Self.configureRequests()
            MobileAds.shared.start { _ in
                Self.log("SDK started")
                self?.loadRewardedAd()
            }
        }
    }

    private func requestTrackingIfNeeded(then next: @escaping () -> Void) {
        #if DEBUG
        // 单元测试宿主里不弹跟踪授权（弹出来没人点，会一直挂在模拟器上，挡住之后的截图）
        if ProcessInfo.processInfo.arguments.contains("-debugSkipATT") || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil { next(); return }
        #endif
        Self.log("ATT status before request=\(ATTrackingManager.trackingAuthorizationStatus.rawValue) (0 notDetermined, 1 restricted, 2 denied, 3 authorized)")
        guard ATTrackingManager.trackingAuthorizationStatus == .notDetermined else { next(); return }
        // 1.3（审核 5.1.1(iv)，Line Reveal 12-15 被指出）：用户在 GDPR 同意弹窗里拒绝后不能再弹系统跟踪授权，只投非个性化广告
        guard Self.mayAskForTracking() else { Self.log("ATT skipped: consent declined"); next(); return }
        ATTrackingManager.requestTrackingAuthorization { status in
            Self.log("ATT result=\(status.rawValue)")
            DispatchQueue.main.async { next() }
        }
    }

    /// 只有不需要 GDPR 同意，或者用户同意了（TCF 用途 1“在设备上存储和读取信息”= 1）时才问跟踪授权
    static func mayAskForTracking(status: ConsentStatus = ConsentInformation.shared.consentStatus,
                                  purposeConsents: String? = UserDefaults.standard.string(forKey: "IABTCF_PurposeConsents")) -> Bool {
        switch status {
        case .notRequired: return true
        case .obtained: return purposeConsents?.first == "1"
        default: return false
        }
    }

    /// 1.0.0 上架（年龄分级 13+）：广告内容上限 Teen
    static func configureRequests() {
        MobileAds.shared.requestConfiguration.maxAdContentRating = .teen
    }

    // MARK: 加载 / 展示
    func loadRewardedAd() {
        guard sdkStarted, rewardedAd == nil, !isLoading else { return }
        guard let adUnitID = AppConfig.rewardedAdUnitID else {
            NSLog("[Ads] rewarded ad unit not configured for this build; ads disabled")
            return
        }
        isLoading = true
        RewardedAd.load(with: adUnitID, request: Request()) { [weak self] ad, error in
            DispatchQueue.main.async {
                guard let self else { return }
                self.isLoading = false
                if let error {
                    Self.log("load failed: \(error.localizedDescription)")
                    // 稍后重试，不影响游戏
                    DispatchQueue.main.asyncAfter(deadline: .now() + 30) { self.loadRewardedAd() }
                    return
                }
                self.rewardedAd = ad
                self.rewardedAd?.fullScreenContentDelegate = self
                self.isAdReady = ad != nil
                Self.log("rewarded ad loaded")
            }
        }
    }

    func showRewardedAd(onReward: @escaping () -> Void) {
        guard let ad = rewardedAd else {
            loadRewardedAd()
            return
        }
        Task { @MainActor in
            ad.present(from: Self.topViewController()) {
                Self.log("user earned reward")
                onReward()
            }
        }
    }

    // MARK: FullScreenContentDelegate
    func adDidDismissFullScreenContent(_ ad: FullScreenPresentingAd) {
        Self.log("ad dismissed")
        resetAndPreload()
    }

    func ad(_ ad: FullScreenPresentingAd, didFailToPresentFullScreenContentWithError error: Error) {
        Self.log("present failed: \(error.localizedDescription)")
        resetAndPreload()
    }

    private func resetAndPreload() {
        rewardedAd = nil
        isAdReady = false
        loadRewardedAd()
    }

    // MARK: 隐私选项（UMP）
    private func updatePrivacyOptionsRequirement() {
        privacyOptionsRequired = ConsentInformation.shared.privacyOptionsRequirementStatus == .required
    }

    func presentPrivacyOptions() {
        Task { @MainActor in
            ConsentForm.presentPrivacyOptionsForm(from: Self.topViewController()) { error in
                if let error { Self.log("privacy options failed: \(error.localizedDescription)") }
            }
        }
    }

    // MARK: 工具
    static func topViewController() -> UIViewController? {
        let root = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)?.rootViewController
        var top = root
        while let presented = top?.presentedViewController { top = presented }
        return top
    }

    private static func log(_ message: String) {
        #if DEBUG
        NSLog("[Ads] %@", message)
        #endif
    }
}
