import StoreKit
import Combine

// MARK: - v14 内购（hj 12-01：第一性原理是赚钱；在这之前金币勇士只有激励广告一条收入）
// 两个商品，都接在已有的东西上：
//  1. VIP（一次性，2.99 美元）：「+50」不用再看广告，点一下直接到账（每天次数和冷却不变）；每日奖励翻倍。
//     这个游戏里的广告全是玩家自己点的激励广告，没有强制弹的，所以卖的不是「去广告」，而是「不用看就拿奖励」。
//  2. 砸存钱罐（消耗型，0.99 美元）：马上砸开，里面的金币翻倍，最少给 PiggyBank.paidMinimum 枚；不占每天免费砸的那一次。
// 金币是虚拟的，不能兑换任何东西。
@MainActor
final class Store: ObservableObject {
    static let shared = Store()
    nonisolated static let vipID = "com.coinbounce.CoinBounce.premium"
    nonisolated static let piggyID = "com.coinbounce.CoinBounce.piggybreak"
    /// v14 补币包（12-02，市场调研里「关键时刻」的小额内购）：金币快用完时出现，500 枚直接到账
    nonisolated static let coinsID = "com.coinbounce.CoinBounce.coins500"
    nonisolated static let coinPackAmount = 500
    /// v14 侧边护栏（12-03，hj 批准）：买一次管 24 小时，这期间推币机两侧掉下去的金币也算玩家的（平时不算，约占 7%–16%）。
    /// 再买是在剩余时间上往后加 24 小时
    nonisolated static let sideGuardID = "com.coinbounce.CoinBounce.sideguard"
    nonisolated static let sideGuardDuration: TimeInterval = 24 * 3600
    nonisolated static let sideGuardKey = "CoinBounce.Store.sideGuardUntil"
    nonisolated static let vipKey = "CoinBounce.Store.vip"

    @Published private(set) var products: [String: Product] = [:]
    /// 买过 VIP（本机记一份，启动时不用等商店回话；以商店的记录为准，会被刷新）
    @Published private(set) var isVIP: Bool
    @Published private(set) var busy = false
    /// 上一次购买没成的原因（界面上提示一下）
    @Published var lastError: String?

    private let defaults: UserDefaults
    private var updates: Task<Void, Never>?
    /// 砸存钱罐买成了：发金币（返回到账几枚）
    var onPiggyPurchased: () -> Int = { PiggyBank.shared.paidBreak() }
    /// 补币包买成了：发金币
    var onCoinPackPurchased: () -> Void = {
        GameState.shared.addCoins(Store.coinPackAmount, source: .other)
        GameState.shared.saveNow()
    }
    /// 侧边护栏管到什么时候（nil = 没买过或早就过期）
    @Published private(set) var sideGuardUntil: Date?
    func sideGuardActive(now: Date = Date()) -> Bool { (sideGuardUntil ?? .distantPast) > now }
    /// 还剩多少秒（0 = 没开）
    func sideGuardRemaining(now: Date = Date()) -> TimeInterval { max(0, (sideGuardUntil ?? .distantPast).timeIntervalSince(now)) }
    /// 买了一次：没开着就从现在起 24 小时，开着就在原来的到期时间上再加 24 小时
    nonisolated static func extendedGuard(until: Date?, now: Date) -> Date {
        max(now, until ?? now).addingTimeInterval(sideGuardDuration)
    }
    /// 现在几点（测试里可以替换）
    var now: () -> Date = { Date() }
    /// 买成的补币包个数（界面上据此飘字、收起按钮）
    @Published private(set) var coinPacksDelivered = 0
    /// 最近一次付费砸罐到账几枚（界面上飘字用）
    @Published private(set) var lastPiggyPayout: Int?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isVIP = defaults.bool(forKey: Self.vipKey)
        let t = defaults.double(forKey: Self.sideGuardKey)
        sideGuardUntil = t > 0 ? Date(timeIntervalSince1970: t) : nil
    }

    /// 启动时调一次：监听交易（包括家人同意、退款、别的设备上买的）、拉商品、核对权益
    func start() {
        guard updates == nil else { return }
        updates = Task { [weak self] in
            for await result in Transaction.updates { await self?.handle(result) }
        }
        Task { await loadProducts(); await refreshEntitlements() }
    }

    func loadProducts() async {
        guard let list = try? await Product.products(for: [Self.vipID, Self.piggyID, Self.coinsID, Self.sideGuardID]) else { return }
        products = Dictionary(uniqueKeysWithValues: list.map { ($0.id, $0) })
    }

    /// 商品的本地价格（「US$0.99」），还没拉到时为 nil
    func price(_ id: String) -> String? { products[id]?.displayPrice }

    /// 买：返回 true = 买成了并且已经发货
    @discardableResult
    func buy(_ id: String) async -> Bool {
        if products[id] == nil { await loadProducts() }
        guard let product = products[id], !busy else { return false }
        busy = true
        defer { busy = false }
        lastError = nil
        do {
            switch try await product.purchase() {
            case .success(let result): return await handle(result)
            case .pending: return false          // 等家长同意等：之后从 Transaction.updates 进来
            case .userCancelled: return false
            @unknown default: return false
            }
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    /// 恢复购买（换手机、重装）
    func restore() async {
        busy = true
        defer { busy = false }
        try? await AppStore.sync()
        await refreshEntitlements()
    }

    func refreshEntitlements() async {
        var vip = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let t) = result, t.productID == Self.vipID, t.revocationDate == nil { vip = true }
        }
        setVIP(vip)
    }

    private func setVIP(_ on: Bool) {
        guard on != isVIP else { return }
        isVIP = on
        defaults.set(on, forKey: Self.vipKey)
    }

    /// 处理一笔交易：验证过的才发货，发完告诉商店「完成」
    @discardableResult
    private func handle(_ result: VerificationResult<Transaction>) async -> Bool {
        guard case .verified(let t) = result else { return false }
        let delivered = deliver(productID: t.productID, revoked: t.revocationDate != nil)
        if delivered { Track.iapPurchase(t.productID) }
        await t.finish()
        return delivered
    }

    /// 一笔验证过的交易该发什么货（和 StoreKit 无关，测试直接调）。revoked = 退款 / 被撤销。返回 true = 发了货
    @discardableResult
    func deliver(productID: String, revoked: Bool) -> Bool {
        switch productID {
        case Self.vipID:
            setVIP(!revoked)
            return !revoked
        case Self.piggyID:
            guard !revoked else { return false }
            lastPiggyPayout = onPiggyPurchased()
            return true
        case Self.sideGuardID:
            guard !revoked else { return false }
            let until = Self.extendedGuard(until: sideGuardUntil, now: now())
            sideGuardUntil = until
            defaults.set(until.timeIntervalSince1970, forKey: Self.sideGuardKey)
            return true
        case Self.coinsID:
            guard !revoked else { return false }
            onCoinPackPurchased()
            coinPacksDelivered += 1
            return true
        default:
            return false
        }
    }
}
