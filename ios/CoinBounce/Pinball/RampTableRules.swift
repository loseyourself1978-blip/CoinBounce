import Foundation
import Combine
import QuartzCore

// MARK: - v14 新弹珠台的规则和金币（纯逻辑，测试直接调；画面和物理在 RampTableProto.swift）
/// 一「球」= 花 1 币发一颗球，到这颗球（和多球大奖多出来的球）全部掉下去为止。按这一球的得分换金币。
struct RampTableRules: Equatable {
    static let coinsPerBall = 1
    /// 多少分换 1 枚金币、一球最多换多少（样台阶段的暂定值，等机器人大量跑局后再校准）
    static let pointsPerCoin = 10000
    static let maxCoinsPerBall = 20
    /// 发球后这么多秒内掉下去，免费还一颗（每球只还一次）
    static let ballSaveTime = 6.0
    /// 连着上坡道：两次之间不超过这么多秒，倍数 +1，最多 3 倍
    static let rampComboWindow = 10.0
    static let maxRampCombo = 3

    enum Event: Equatable { case bumper, sling, drop, dropsComplete, target, ramp, hole, ballSaved }

    private(set) var turnActive = false
    /// 这一球到现在的得分
    private(set) var score = 0
    private(set) var rampCombo = 0
    private var lastRamp = -Double.infinity
    private(set) var balls = 0, coinsWon = 0, bestScore = 0, jackpots = 0

    mutating func startTurn() {
        turnActive = true
        score = 0
        rampCombo = 0
        lastRamp = -.infinity
        balls += 1
    }

    /// 记一次事件，返回这次加了多少分（没在打的时候不计分）
    @discardableResult
    mutating func add(_ e: Event, at time: Double) -> Int {
        guard turnActive else { return 0 }
        let pts: Int
        switch e {
        case .bumper: pts = 100
        case .sling: pts = 10
        case .drop: pts = 300
        case .dropsComplete: pts = 5000; jackpots += 1
        case .target: pts = 500
        case .hole: pts = 2000
        case .ballSaved: pts = 0
        case .ramp:
            rampCombo = time - lastRamp <= Self.rampComboWindow ? min(Self.maxRampCombo, rampCombo + 1) : 1
            lastRamp = time
            pts = 1000 * rampCombo
        }
        score += pts
        return pts
    }

    static func coins(forScore s: Int) -> Int { min(maxCoinsPerBall, max(0, s) / pointsPerCoin) }

    /// 这一球结束，返回换到的金币
    mutating func endTurn() -> Int {
        guard turnActive else { return 0 }
        turnActive = false
        let c = Self.coins(forScore: score)
        coinsWon += c
        bestScore = max(bestScore, score)
        return c
    }
}

/// 把规则、钱包和 3D 台子接起来。画面只看它发布出来的东西
final class RampTableGame: ObservableObject {
    struct Banner: Equatable { let id: Int; let text: String; let big: Bool }

    let scene = RampTableScene()
    @Published private(set) var rules = RampTableRules()
    @Published private(set) var banner: Banner?
    @Published private(set) var outOfCoins = false
    /// 上一球换到的金币（nil = 还没打完过）
    @Published private(set) var lastWin: Int?
    private let wallet: PachinkoWallet
    private var bannerID = 0

    init(wallet: PachinkoWallet = .pinball()) {
        self.wallet = wallet
        scene.onEvent = { [weak self] e in self?.handle(e) }
        scene.onWantsTurn = { [weak self] in self?.launchTapped() }
        scene.onTurnEnd = { [weak self] in self?.finishTurn() }
    }

    var balance: Int { wallet.balance() }

    /// 点了发射（或者右半屏）：还没开始就先扣 1 币
    func launchTapped() {
        if !rules.turnActive {
            guard wallet.spend(RampTableRules.coinsPerBall) else {
                outOfCoins = true
                return
            }
            outOfCoins = false
            lastWin = nil
            rules.startTurn()
            scene.turnPaid = true
        }
        scene.launch()
    }

    private func handle(_ e: RampTableRules.Event) {
        let pts = rules.add(e, at: CACurrentMediaTime())
        switch e {
        case .dropsComplete: show("JACKPOT +\(pts)", big: true)
        case .ramp: show(rules.rampCombo > 1 ? "RAMP ×\(rules.rampCombo)  +\(pts)" : "RAMP +\(pts)")
        case .hole: show("HOLE +\(pts)")
        case .target, .drop: if pts > 0 { show("+\(pts)") }
        case .ballSaved: show("BALL SAVED")
        case .bumper, .sling: break
        }
    }

    private func finishTurn() {
        guard rules.turnActive else { return }
        let score = rules.score
        let c = rules.endTurn()
        if ProcessInfo.processInfo.arguments.contains("-protoLog") { print("PBG TURN score=\(score) coins=\(c)") }
        if c > 0 { wallet.credit(c) }
        lastWin = c
        scene.turnPaid = false
    }

    /// 离开时这一球还没打完：按到现在的得分结算
    func settle() { finishTurn() }

    private func show(_ text: String, big: Bool = false) {
        bannerID += 1
        let mine = bannerID
        banner = Banner(id: mine, text: text, big: big)
        DispatchQueue.main.asyncAfter(deadline: .now() + (big ? 2.2 : 0.9)) { [weak self] in
            if self?.banner?.id == mine { self?.banner = nil }
        }
    }
}
