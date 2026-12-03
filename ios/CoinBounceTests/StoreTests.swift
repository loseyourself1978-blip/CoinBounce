import XCTest
import StoreKitTest
@testable import CoinBounce

/// v14 内购：用 Xcode 的本地商店（Products.storekit），不连苹果的服务器。
/// 这里测：一笔交易该发什么货、权益核对。从本地商店拉商品在测试宿主里时灵时不灵（有时一个都拉不到），不作为测试。弹系统购买页那一步（product.purchase）在没有界面的测试里会一直等，
/// 本地商店代买（session.buyProduct）在测试宿主里报 notEntitled，所以真正的购买在真机沙盒里手动测
@MainActor
final class StoreTests: XCTestCase {
    private var session: SKTestSession!
    private var defaults: UserDefaults!

    override func setUp() async throws {
        session = try SKTestSession(configurationFileNamed: "Products")
        session.disableDialogs = true
        session.clearTransactions()
        defaults = UserDefaults(suiteName: "StoreTests")!
        defaults.removePersistentDomain(forName: "StoreTests")
    }

    override func tearDown() async throws {
        session.clearTransactions()
    }

    /// 最多等 5 秒，等到条件成立
    private func wait(_ what: String, until condition: @escaping () -> Bool) async {
        for _ in 0..<100 {
            if condition() { return }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTFail("等不到：\(what)")
    }

    /// 砸存钱罐是消耗型：一笔交易发一次货，可以再买；不会变成 VIP；退款的那笔不发货
    func test_piggyDelivery_eachTransactionPaysOnce() {
        let store = Store(defaults: defaults)
        var delivered = 0
        store.onPiggyPurchased = { delivered += 1; return 300 }
        XCTAssertTrue(store.deliver(productID: Store.piggyID, revoked: false))
        XCTAssertEqual(delivered, 1)
        XCTAssertEqual(store.lastPiggyPayout, 300)
        XCTAssertTrue(store.deliver(productID: Store.piggyID, revoked: false))
        XCTAssertEqual(delivered, 2)
        XCTAssertFalse(store.deliver(productID: Store.piggyID, revoked: true))
        XCTAssertEqual(delivered, 2)
        XCTAssertFalse(store.isVIP)
        XCTAssertFalse(store.deliver(productID: "com.example.unknown", revoked: false), "不认识的商品不发货")
    }

    /// 补币包是消耗型：一笔交易发一次 500 枚；退款的那笔不发
    func test_coinPackDelivery() {
        let store = Store(defaults: defaults)
        var delivered = 0
        store.onCoinPackPurchased = { delivered += 1 }
        XCTAssertTrue(store.deliver(productID: Store.coinsID, revoked: false))
        XCTAssertTrue(store.deliver(productID: Store.coinsID, revoked: false))
        XCTAssertFalse(store.deliver(productID: Store.coinsID, revoked: true))
        XCTAssertEqual(delivered, 2)
        XCTAssertEqual(store.coinPacksDelivered, 2)
        XCTAssertEqual(Store.coinPackAmount, 500)
        XCTAssertFalse(store.isVIP)
    }

    /// 补币包按钮什么时候出现：金币低于 10 出现；商品没拉到不出现；回到 30 以上收起；
    /// 点了关闭以后，要等金币先回到 30 以上、再掉下来，才会再出现
    func test_coinPackOffer_showsWhenLow_andRespectsDismiss() {
        var o = CoinPackOfferState()
        o.update(coins: 50, available: true)
        XCTAssertFalse(o.visible)
        o.update(coins: 9, available: false)
        XCTAssertFalse(o.visible, "商品没拉到（没网）不出现")
        o.update(coins: 9, available: true)
        XCTAssertTrue(o.visible)
        o.update(coins: 20, available: true)
        XCTAssertTrue(o.visible, "10 到 30 之间不来回闪")
        o.update(coins: 30, available: true)
        XCTAssertFalse(o.visible)
        o.update(coins: 3, available: true)
        XCTAssertTrue(o.visible)
        o.dismiss()
        XCTAssertFalse(o.visible)
        o.update(coins: 0, available: true)
        XCTAssertFalse(o.visible, "关掉以后不缠着人")
        o.update(coins: 40, available: true)
        o.update(coins: 5, available: true)
        XCTAssertTrue(o.visible, "金币回去过再掉下来，才再出现")
    }

    /// 侧边护栏：买一次管 24 小时；开着再买是在到期时间上再加 24 小时；过期以后再买从现在算；记在本机；退款的那笔不算
    func test_sideGuard_extends_expires_persists() {
        let store = Store(defaults: defaults)
        var clock = Date(timeIntervalSince1970: 1_800_000_000)
        store.now = { clock }
        XCTAssertFalse(store.sideGuardActive(now: clock))
        XCTAssertEqual(store.sideGuardRemaining(now: clock), 0)
        XCTAssertTrue(store.deliver(productID: Store.sideGuardID, revoked: false))
        XCTAssertTrue(store.sideGuardActive(now: clock))
        XCTAssertEqual(store.sideGuardRemaining(now: clock), 24 * 3600, accuracy: 0.5)
        clock += 3600
        XCTAssertTrue(store.deliver(productID: Store.sideGuardID, revoked: false))
        XCTAssertEqual(store.sideGuardRemaining(now: clock), 47 * 3600, accuracy: 0.5, "在剩下的 23 小时上再加 24 小时")
        XCTAssertFalse(store.deliver(productID: Store.sideGuardID, revoked: true))
        XCTAssertEqual(store.sideGuardRemaining(now: clock), 47 * 3600, accuracy: 0.5)
        XCTAssertTrue(Store(defaults: defaults).sideGuardActive(now: clock), "重开 App 还在")
        clock += 48 * 3600
        XCTAssertFalse(store.sideGuardActive(now: clock), "过期")
        XCTAssertTrue(store.deliver(productID: Store.sideGuardID, revoked: false))
        XCTAssertEqual(store.sideGuardRemaining(now: clock), 24 * 3600, accuracy: 0.5, "过期以后再买从现在算")
        XCTAssertEqual(SideGuardButton.clock(47 * 3600 + 5 * 60), "47:05")
        XCTAssertEqual(SideGuardButton.clock(125), "2:05")
    }

    /// VIP 是一次性的：买完就是 VIP，记在本机，重开 App 不用等商店回话；退款以后取消
    func test_vipDelivery_persists_andRefundRemovesIt() {
        let store = Store(defaults: defaults)
        XCTAssertFalse(store.isVIP)
        XCTAssertTrue(store.deliver(productID: Store.vipID, revoked: false))
        XCTAssertTrue(store.isVIP)
        XCTAssertTrue(defaults.bool(forKey: Store.vipKey))
        XCTAssertTrue(Store(defaults: defaults).isVIP)
        XCTAssertFalse(store.deliver(productID: Store.vipID, revoked: true))
        XCTAssertFalse(store.isVIP)
        XCTAssertFalse(defaults.bool(forKey: Store.vipKey))
    }

    /// 没买过：核对权益以后不是 VIP；本机记着是 VIP 但商店里没有这笔（比如退款了），核对以后取消
    func test_noPurchase_isNotVIP_andStaleFlagIsCleared() async {
        defaults.set(true, forKey: Store.vipKey)
        let store = Store(defaults: defaults)
        XCTAssertTrue(store.isVIP)
        await store.refreshEntitlements()
        XCTAssertFalse(store.isVIP)
        XCTAssertFalse(defaults.bool(forKey: Store.vipKey))
    }
}
