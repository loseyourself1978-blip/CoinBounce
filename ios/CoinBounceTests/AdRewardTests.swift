import XCTest
import UserMessagingPlatform
@testable import CoinBounce

// ============================================================
// MARK: - 激励广告领金币
// ============================================================

private final class FakeAdPresenter: RewardedAdPresenting {
    var adsEnabled = true
    var isAdReady = true
    var completes: Bool
    private(set) var shown = 0
    init(completes: Bool) { self.completes = completes }
    func showRewardedAd(onReward: @escaping () -> Void) {
        shown += 1
        if completes { onReward() }   // 用户看完；false 表示中途关闭
    }
}

final class AdRewardTests: XCTestCase {
    var state: GameState!
    private var originalPresenter: RewardedAdPresenting!
    let day1 = DateComponents(calendar: .current, year: 2026, month: 10, day: 26, hour: 23, minute: 50).date!
    let day2 = DateComponents(calendar: .current, year: 2026, month: 10, day: 27, hour: 0, minute: 5).date!

    override func setUp() {
        super.setUp()
        state = GameState.shared
        state.saveStore = SaveStore(defaults: UserDefaults(suiteName: "AdRewardTests")!, key: "AdRewardTests.SaveData")
        state.saveStore.clear()
        originalPresenter = state.adPresenter
        state.resetForTesting()   // v12.0：清掉还没落下的奖励金币
        state.availableCoins = 0
        state.adRewardDay = nil
        state.adRewardsClaimed = 0
        state.lastAdRewardAt = nil
    }

    override func tearDown() {
        state.adPresenter = originalPresenter
        state.adRewardDay = nil
        state.adRewardsClaimed = 0
        state.lastAdRewardAt = nil
        state.clearRewardQueueForTesting()
        super.tearDown()
    }

    func test_adMobAppID_matchesInfoPlist() {
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "GADApplicationIdentifier") as? String, AppConfig.adMobAppID)
        XCTAssertEqual(AppConfig.adMobAppID, "ca-app-pub-9469890002230148~5839128885")
    }

    func test_debugBuild_alwaysUsesTestAdUnit() {
        XCTAssertEqual(AppConfig.rewardedAdUnitID(isDebug: true, production: "ca-app-pub-9469890002230148/1234567890"), AppConfig.testRewardedAdUnitID)
        #if DEBUG
        XCTAssertEqual(AppConfig.rewardedAdUnitID, AppConfig.testRewardedAdUnitID)
        #endif
    }

    func test_releaseBuild_neverUsesTestOrPlaceholderAdUnit() {
        for bad in ["REPLACE_WITH_REWARDED_AD_UNIT_ID", "", AppConfig.testRewardedAdUnitID, "ca-app-pub-9469890002230148/"] {
            XCTAssertNil(AppConfig.rewardedAdUnitID(isDebug: false, production: bad), "正式版不能用：\(bad)")
        }
        XCTAssertEqual(AppConfig.rewardedAdUnitID(isDebug: false, production: "ca-app-pub-9469890002230148/1234567890"),
                       "ca-app-pub-9469890002230148/1234567890")
    }

    func test_productionAdUnit_isConfigured() {
        XCTAssertEqual(AppConfig.productionRewardedAdUnitID, "ca-app-pub-9469890002230148/4967407051")
        XCTAssertEqual(AppConfig.rewardedAdUnitID(isDebug: false, production: AppConfig.productionRewardedAdUnitID),
                       "ca-app-pub-9469890002230148/4967407051", "正式版使用正式激励广告单元")
    }

    func test_adsDisabled_hidesAdRewardButton() {
        let fake = FakeAdPresenter(completes: true)
        fake.adsEnabled = false
        state.adPresenter = fake
        state.availableCoins = 0
        XCTAssertFalse(state.canOfferAdReward(now: day1), "没有可用广告单元时不显示领币按钮")
        state.requestFreeCoins()
        XCTAssertEqual(fake.shown, 0)
    }

    func test_offer_onlyBelowThreshold() {
        state.adPresenter = FakeAdPresenter(completes: true)
        state.availableCoins = GameConstants.adRewardCoinThreshold - 1
        XCTAssertTrue(state.canOfferAdReward(now: day1))
        state.availableCoins = GameConstants.adRewardCoinThreshold
        XCTAssertFalse(state.canOfferAdReward(now: day1), "金币达到阈值时不显示领币按钮")
    }

    func test_completedAd_grantsCoins() {
        let fake = FakeAdPresenter(completes: true)
        state.adPresenter = fake
        state.requestFreeCoins()
        XCTAssertEqual(fake.shown, 1)
        XCTAssertEqual(state.availableCoins, 0, "v12.0：不直接入账")
        XCTAssertEqual(state.pendingRewardDrops, GameConstants.adRewardCoins, "50 枚从顶部落下")
    }

    func test_closedEarly_grantsNothing() {
        let fake = FakeAdPresenter(completes: false)
        state.adPresenter = fake
        state.requestFreeCoins()
        XCTAssertEqual(fake.shown, 1)
        XCTAssertEqual(state.availableCoins + state.pendingRewardDrops, 0, "没看完不发金币")
        XCTAssertEqual(state.adRewardsUsed(), 0, "没看完不占用次数")
    }

    func test_adNotReady_doesNothing() {
        let fake = FakeAdPresenter(completes: true)
        fake.isAdReady = false
        state.adPresenter = fake
        state.requestFreeCoins()
        XCTAssertEqual(fake.shown, 0)
        XCTAssertEqual(state.availableCoins + state.pendingRewardDrops, 0)
    }

    /// v11.8：顶部的领币按钮一直在，余额多少都能看广告领币
    func test_enoughCoins_canStillWatchAd() {
        let fake = FakeAdPresenter(completes: true)
        state.adPresenter = fake
        state.availableCoins = 500
        XCTAssertTrue(state.canClaimAdReward())
        XCTAssertFalse(state.canOfferAdReward(), "余额充足时投币按钮旁不额外弹出大按钮")
        state.requestFreeCoins()
        XCTAssertEqual(fake.shown, 1)
        XCTAssertEqual(state.availableCoins, 500)
        XCTAssertEqual(state.pendingRewardDrops, GameConstants.adRewardCoins)
    }

    /// v11.8：顶部看广告按钮点过一次后不再闪烁，记在存档里
    func test_adHintSeen_isSaved() {
        state.adHintSeen = false
        state.saveNow()
        XCTAssertEqual(state.saveStore.load()?.adHintSeen, false)
        state.adHintSeen = true
        state.saveNow()
        let saved = state.saveStore.load()!
        XCTAssertEqual(saved.adHintSeen, true)
        state.adHintSeen = false
        state.applySave(saved)
        XCTAssertTrue(state.adHintSeen)
        XCTAssertFalse(SaveData.fresh.adHintSeen ?? false, "首次安装要闪烁提示")
    }

    /// v11.8：两次领币之间冷却 90 秒
    func test_cooldown_blocksSecondClaimFor90s() {
        let fake = FakeAdPresenter(completes: true)
        state.adPresenter = fake
        XCTAssertTrue(state.grantAdReward(now: day1))
        XCTAssertFalse(state.canClaimAdReward(now: day1.addingTimeInterval(30)), "30 秒内不能再领")
        XCTAssertEqual(state.adRewardCooldownRemaining(now: day1.addingTimeInterval(30)), 60, accuracy: 0.001)
        XCTAssertFalse(state.canClaimAdReward(now: day1.addingTimeInterval(89)))
        XCTAssertTrue(state.canClaimAdReward(now: day1.addingTimeInterval(GameConstants.adRewardCooldown)), "90 秒后可以再领")
        XCTAssertEqual(GameConstants.adRewardCooldown, 90)
    }

    func test_cooldown_requestFreeCoinsShowsNothing() {
        let fake = FakeAdPresenter(completes: true)
        state.adPresenter = fake
        state.requestFreeCoins()
        state.requestFreeCoins()
        XCTAssertEqual(fake.shown, 1, "冷却中第二次点不放广告")
        XCTAssertEqual(state.pendingRewardDrops, GameConstants.adRewardCoins)
    }

    func test_dailyLimit() {
        state.adPresenter = FakeAdPresenter(completes: true)
        for _ in 0..<GameConstants.adRewardDailyLimit {
            XCTAssertTrue(state.grantAdReward(now: day1))
        }
        XCTAssertFalse(state.grantAdReward(now: day1), "超过每日上限不发")
        XCTAssertEqual(state.pendingRewardDrops, GameConstants.adRewardCoins * GameConstants.adRewardDailyLimit)
        state.availableCoins = 0
        XCTAssertFalse(state.canOfferAdReward(now: day1), "用完次数后不再显示领币按钮")
    }

    func test_limitResetsNextLocalDay() {
        state.adPresenter = FakeAdPresenter(completes: true)
        for _ in 0..<GameConstants.adRewardDailyLimit { state.grantAdReward(now: day1) }
        XCTAssertEqual(state.adRewardsUsed(on: day2), 0, "跨日归零")
        state.availableCoins = 0
        XCTAssertTrue(state.canOfferAdReward(now: day2))
        XCTAssertTrue(state.grantAdReward(now: day2))
        XCTAssertEqual(state.adRewardsUsed(on: day2), 1)
    }

    func test_adRewardCount_isSaved() {
        state.grantAdReward(now: day1)
        state.grantAdReward(now: day1)
        state.saveNow()
        let loaded = state.saveStore.load()
        XCTAssertEqual(loaded?.adRewardDay, GameState.dayKey(for: day1))
        XCTAssertEqual(loaded?.adRewardsClaimed, 2)
    }

    func test_oldSaveWithoutAdFields_loads() throws {
        let json = #"{"availableCoins":7,"totalCoinsWon":0,"fruitsLit":[false,false,false,false,false,false,false],"hasDroppedFirstCoin":true}"#
        let data = try JSONDecoder().decode(SaveData.self, from: Data(json.utf8))
        XCTAssertEqual(data.availableCoins, 7)
        XCTAssertNil(data.adRewardDay)
        state.applySave(data)
        XCTAssertEqual(state.adRewardsClaimed, 0)
    }

    // MARK: 1.0.0 上架：TestFlight 构建用测试广告
    func test_testFlightBuild_usesTestAdUnit() {
        let prod = "ca-app-pub-9469890002230148/1234567890"
        XCTAssertEqual(AppConfig.rewardedAdUnitID(isDebug: false, isTestFlight: true, production: prod), AppConfig.testRewardedAdUnitID, "TestFlight 用测试广告")
        XCTAssertEqual(AppConfig.rewardedAdUnitID(isDebug: false, isTestFlight: false, production: prod), prod, "App Store 用正式广告")
        XCTAssertTrue(AppConfig.isTestFlightReceipt(URL(fileURLWithPath: "/var/mobile/Containers/Data/Application/X/StoreKit/sandboxReceipt")))
        XCTAssertFalse(AppConfig.isTestFlightReceipt(URL(fileURLWithPath: "/var/mobile/Containers/Data/Application/X/StoreKit/receipt")))
        XCTAssertFalse(AppConfig.isTestFlightReceipt(nil))
    }

    /// v14 VIP：不用看广告，点一下直接到账；每天次数和冷却照旧
    func test_vip_claimsWithoutAd_sameLimits() {
        let saved = state.isVIP
        defer { state.isVIP = saved }
        state.isVIP = { true }
        state.creditAdRewardDirectly = true
        defer { state.creditAdRewardDirectly = false }
        state.lastAdRewardAt = nil
        let before = state.availableCoins, used = state.adRewardsUsed(on: Date())
        state.requestFreeCoins()
        XCTAssertEqual(state.availableCoins, before + GameConstants.adRewardCoins, "没放广告也到账")
        XCTAssertEqual(state.adRewardsUsed(on: Date()), used + 1)
        state.requestFreeCoins()
        XCTAssertEqual(state.availableCoins, before + GameConstants.adRewardCoins, "冷却中不能连着领")
    }
}

// 审核 5.1.1(iv)：GDPR 同意弹窗拒绝后不能再弹系统跟踪授权
@MainActor
final class ConsentTrackingOrderTests: XCTestCase {
    func test_askTracking_onlyWhenConsentNotRequiredOrGiven() {
        XCTAssertTrue(AdsManager.mayAskForTracking(status: .notRequired, purposeConsents: nil))
        XCTAssertTrue(AdsManager.mayAskForTracking(status: .obtained, purposeConsents: "1111111111"))
        XCTAssertFalse(AdsManager.mayAskForTracking(status: .obtained, purposeConsents: "0000000000"), "拒绝后不能弹")
        XCTAssertFalse(AdsManager.mayAskForTracking(status: .obtained, purposeConsents: nil))
        XCTAssertFalse(AdsManager.mayAskForTracking(status: .required, purposeConsents: "1"))
        XCTAssertFalse(AdsManager.mayAskForTracking(status: .unknown, purposeConsents: "1"))
    }
}
