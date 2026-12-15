import Foundation
import Combine
import QuartzCore

// MARK: - v14 新弹珠台的规则和金币（纯逻辑，测试直接调；画面和物理在 RampTableProto.swift）
/// 一「球」= 花 1 币发一颗球，到这颗球（和多球大奖多出来的球）全部掉下去为止。按这一球的得分换金币。
struct RampTableRules: Equatable, Codable {
    static let coinsPerBall = 1
    /// 多少分换 1 枚金币、一球最多换多少。11-29 校准：模拟器里原速、-botSkill 0.65（35% 的机会不出手，出手慢 0–0.12 秒）打了 44 球，
    /// 平均一球 3589 分、中位数 1100 分，按这个比例平均返还约 0.89 枚/球。每球都打中的机器人平均 2.8 万分，所以一球封顶 10 枚。
    /// 样本只有 44 球，上线后要按真人数据再调
    static let pointsPerCoin = 3000
    static let maxCoinsPerBall = 10
    /// 发球后这么多秒内掉下去，免费还一颗（每球只还一次）
    static let ballSaveTime = 6.0
    /// 连着上坡道：两次之间不超过这么多秒，倍数 +1，最多 3 倍
    static let rampComboWindow = 10.0
    static let maxRampCombo = 3
    static let missionReward = 3000

    enum Event: Equatable {
        case bumper, sling, drop, dropsComplete, target, ramp, hole, ballSaved
        /// 1.3 下半场：球滚过转盘、被喷泉冲走、两个喷泉都中点亮救球柱、救球柱救下一球、球进右下的嘴、中央机关（金字塔/火山）突起弹球
        case spinner, fountain, postLit, postSave, scoop, pop
        /// 机关当场送的 1 枚金币（嘴每次都送，喷泉和突起有一定机会）
        case bonusCoin
    }

    /// 任务：一个做完换下一个，四个轮着来。进度跨球保留（这一球没做完，下一球接着做）
    enum Mission: Int, CaseIterable, Codable {
        case bumpers, ramps, tablets, vortex, turntable
        var goal: Int {
            switch self {
            case .bumpers: return 8
            case .ramps: return 2
            case .tablets: return 3
            case .vortex: return 1
            case .turntable: return 3
            }
        }
        var next: Mission { Mission(rawValue: (rawValue + 1) % Mission.allCases.count)! }
        func counts(_ e: Event) -> Bool {
            switch (self, e) {
            case (.bumpers, .bumper), (.ramps, .ramp), (.tablets, .drop), (.tablets, .dropsComplete), (.vortex, .hole), (.turntable, .spinner): return true
            default: return false
            }
        }
    }

    struct Outcome: Equatable {
        var points = 0
        /// 这一下正好做完的任务
        var completed: Mission?
        /// 当场送的金币（不等这一球结束）
        var coins = 0
    }

    private(set) var turnActive = false
    /// 这一球到现在的得分
    private(set) var score = 0
    private(set) var rampCombo = 0
    private var lastRamp = -Double.greatestFiniteMagnitude
    private(set) var mission = Mission.bumpers
    private(set) var missionProgress = 0
    private(set) var balls = 0, coinsWon = 0, bestScore = 0, jackpots = 0, missionsDone = 0, bonusCoins = 0

    mutating func startTurn() {
        turnActive = true
        score = 0
        rampCombo = 0
        lastRamp = -.greatestFiniteMagnitude
        balls += 1
    }

    /// 记一次事件，返回这次加了多少分、有没有做完任务（没在打的时候不计）
    @discardableResult
    mutating func add(_ e: Event, at time: Double) -> Outcome {
        guard turnActive else { return Outcome() }
        var out = Outcome()
        switch e {
        case .bumper: out.points = 100
        case .sling: out.points = 10
        case .drop: out.points = 300
        case .dropsComplete: out.points = 5000; jackpots += 1
        case .target: out.points = 500
        case .hole: out.points = 2000
        case .ballSaved, .postLit, .postSave: out.points = 0
        case .spinner: out.points = 150
        case .fountain: out.points = 300
        case .pop: out.points = 400
        case .bonusCoin: out.points = 0; out.coins = 1; bonusCoins += 1; coinsWon += 1
        case .scoop: out.points = 1500
        case .ramp:
            rampCombo = time - lastRamp <= Self.rampComboWindow ? min(Self.maxRampCombo, rampCombo + 1) : 1
            lastRamp = time
            out.points = 1000 * rampCombo
        }
        if mission.counts(e) {
            missionProgress += 1
            if missionProgress >= mission.goal {
                out.completed = mission
                out.points += Self.missionReward
                missionsDone += 1
                mission = mission.next
                missionProgress = 0
            }
        }
        score += out.points
        return out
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

/// 存档：任务进度和统计（帮助页用）。打到一半的球不存：离开时已经结算
struct RampTableStore {
    var defaults: UserDefaults = .standard
    var key = "rampTable.rules.v1"
    func load() -> RampTableRules? {
        guard let d = defaults.data(forKey: key), var r = try? JSONDecoder().decode(RampTableRules.self, from: d) else { return nil }
        _ = r.endTurn()      // 万一存下来的是打到一半的
        return r
    }
    func save(_ r: RampTableRules) {
        if let d = try? JSONEncoder().encode(r) { defaults.set(d, forKey: key) }
    }
}

/// 把规则、钱包和 3D 台子接起来。画面只看它发布出来的东西
final class RampTableGame: ObservableObject {
    struct Banner: Equatable { let id: Int; let text: String; let big: Bool }

    let scene: RampTableScene
    let theme: PinballTheme
    @Published private(set) var rules: RampTableRules
    @Published private(set) var banner: Banner?
    @Published private(set) var outOfCoins = false
    /// 上一球换到的金币（nil = 还没打完过）
    @Published private(set) var lastWin: Int?
    private let wallet: PachinkoWallet
    private let store: RampTableStore?
    private var bannerID = 0
    private let logging = ProcessInfo.processInfo.arguments.contains("-protoLog")
    /// 调试版专用：-protoFreePlay 发球不扣币（让机器人长时间跑局校准用）。正式版里永远是 false
    #if DEBUG
    private let freePlay = ProcessInfo.processInfo.arguments.contains("-protoFreePlay")
    #else
    private let freePlay = false
    #endif

    init(theme: PinballTheme = .pharaoh, wallet: PachinkoWallet = .pinball(), store: RampTableStore? = RampTableStore()) {
        self.theme = theme
        self.scene = RampTableScene(theme: theme)
        self.wallet = wallet
        var store = store
        store?.key = theme.storeKey      // 两张台各存各的（法老台沿用原来的键）
        self.store = store
        rules = store?.load() ?? RampTableRules()
        scene.onEvent = { [weak self] e in self?.handle(e) }
        scene.onWantsTurn = { [weak self] in self?.launchTapped() }
        scene.onTurnEnd = { [weak self] in self?.finishTurn() }
    }

    var balance: Int { wallet.balance() }

    /// 点了发射（或者右半屏）：还没开始就先扣 1 币
    func launchTapped() {
        if !rules.turnActive {
            guard freePlay || wallet.spend(RampTableRules.coinsPerBall) else {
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

    func clearOutOfCoins() { outOfCoins = false }

    func handle(_ e: RampTableRules.Event) {
        let out = rules.add(e, at: scene.clock)
        let base = out.completed == nil ? out.points : out.points - RampTableRules.missionReward
        switch e {
        case .dropsComplete: show(String(localized: "JACKPOT +\(base)"), big: true)
        case .ramp: show(rules.rampCombo > 1 ? String(localized: "RAMP ×\(rules.rampCombo) +\(base)") : String(localized: "RAMP +\(base)"))
        case .hole: show(String(localized: "VORTEX +\(base)"))
        case .target, .drop: if base > 0 { show("+\(base)") }
        case .ballSaved: show(String(localized: "BALL SAVED"))
        case .scoop: show(theme == .pharaoh ? String(localized: "PHARAOH'S MOUTH +\(base)") : String(localized: "T-REX BITE +\(base)"))
        case .postLit: show(String(localized: "RESCUE POST LIT"))
        case .postSave: show(String(localized: "RESCUED!"))
        case .spinner: show(String(localized: "SPIN +\(base)"))
        case .fountain: show(theme == .pharaoh ? String(localized: "FOUNTAIN +\(base)") : String(localized: "GEYSER +\(base)"))
        case .pop: show(theme == .pharaoh ? String(localized: "PYRAMID +\(base)") : String(localized: "VOLCANO +\(base)"))
        case .bonusCoin:
            if out.coins > 0 {
                wallet.credit(out.coins)
                if logging { print("PBG BONUS coins=\(out.coins)") }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.show(String(localized: "+1 COIN"), big: false) }
                DispatchQueue.main.async { AudioManager.shared.play(.coinDrop) }
            }
        case .bumper, .sling: break
        }
        if out.completed != nil {
            // 任务完成的字晚一点出，不和上面那条抢
            DispatchQueue.main.asyncAfter(deadline: .now() + (e == .dropsComplete ? 2.3 : 0.95)) { [weak self] in
                self?.show(String(localized: "MISSION COMPLETE +\(RampTableRules.missionReward)"), big: e != .dropsComplete)
            }
            DispatchQueue.main.async { AudioManager.shared.play(.winBig) }
        }
    }

    private func finishTurn() {
        guard rules.turnActive else { return }
        let score = rules.score
        let c = rules.endTurn()
        if logging { print("PBG TURN score=\(score) coins=\(c)") }
        if c > 0 { wallet.credit(c) }
        lastWin = c
        scene.turnPaid = false
        store?.save(rules)
    }

    /// 离开时这一球还没打完：按到现在的得分结算
    func settle() {
        finishTurn()
        store?.save(rules)
    }

    private func show(_ text: String, big: Bool = false) {
        bannerID += 1
        let mine = bannerID
        banner = Banner(id: mine, text: text, big: big)
        DispatchQueue.main.asyncAfter(deadline: .now() + (big ? 2.2 : 0.9)) { [weak self] in
            if self?.banner?.id == mine { self?.banner = nil }
        }
    }
}

extension RampTableRules.Mission {
    /// 屏幕上那一行任务说明
    func title(progress: Int) -> String {
        switch self {
        case .bumpers: return String(localized: "Mission: hit the bumpers \(progress)/\(goal)")
        case .ramps: return String(localized: "Mission: shoot the ramp \(progress)/\(goal)")
        case .tablets: return String(localized: "Mission: knock down the tablets \(progress)/\(goal)")
        case .vortex: return String(localized: "Mission: sink a ball in the vortex \(progress)/\(goal)")
        case .turntable: return String(localized: "Mission: roll over the turntable \(progress)/\(goal)")
        }
    }
}
