import XCTest
@testable import CoinBounce

/// v14 新弹珠台的规则：计分、连上坡道的倍数、换金币
final class RampTableTests: XCTestCase {
    func test_noPoints_beforeTurnStarts() {
        var r = RampTableRules()
        XCTAssertEqual(r.add(.bumper, at: 0).points, 0)
        XCTAssertEqual(r.endTurn(), 0, "没开始的一球结算不给币")
        XCTAssertEqual(r.balls, 0)
    }

    func test_points_perEvent() {
        var r = RampTableRules()
        r.startTurn()
        XCTAssertEqual(r.add(.bumper, at: 0).points, 100)
        XCTAssertEqual(r.add(.sling, at: 0).points, 10)
        XCTAssertEqual(r.add(.drop, at: 0).points, 300)
        XCTAssertEqual(r.add(.target, at: 0).points, 500)
        XCTAssertEqual(r.add(.hole, at: 0).points, 2000)
        XCTAssertEqual(r.add(.dropsComplete, at: 0).points, 5000)
        XCTAssertEqual(r.add(.ballSaved, at: 0).points, 0)
        XCTAssertEqual(r.score, 7910, "第一个任务是撞 8 次蘑菇柱，这里只撞了 1 次，没有任务奖")
        XCTAssertEqual(r.jackpots, 1)
    }

    func test_rampCombo_buildsWithinWindow_capsAtThree_resetsAfter() {
        var r = RampTableRules()
        r.startTurn()
        XCTAssertEqual(r.add(.ramp, at: 0).points, 1000)
        XCTAssertEqual(r.add(.ramp, at: 5).points, 2000)
        XCTAssertEqual(r.add(.ramp, at: 12).points, 3000)
        XCTAssertEqual(r.add(.ramp, at: 15).points, 3000, "最多 3 倍")
        XCTAssertEqual(r.add(.ramp, at: 15 + RampTableRules.rampComboWindow + 0.1).points, 1000, "隔太久从头算")
    }

    /// 任务：撞 8 次蘑菇柱 → 上 2 次坡道 → 打倒 3 块石牌 → 进 1 次漩涡，做完一个奖 3000 分换下一个，四个轮完回到第一个；进度跨球保留
    func test_missions_cycleAndReward_andProgressSurvivesTurns() {
        var r = RampTableRules()
        r.startTurn()
        for _ in 0..<7 { XCTAssertNil(r.add(.bumper, at: 0).completed) }
        XCTAssertEqual(r.missionProgress, 7)
        _ = r.endTurn()
        r.startTurn()
        XCTAssertEqual(r.missionProgress, 7, "下一球接着做")
        let done = r.add(.bumper, at: 0)
        XCTAssertEqual(done.completed, .bumpers)
        XCTAssertEqual(done.points, 100 + RampTableRules.missionReward)
        XCTAssertEqual(r.mission, .ramps)
        XCTAssertNil(r.add(.bumper, at: 1).completed, "换了任务以后蘑菇柱不算进度")
        XCTAssertEqual(r.missionProgress, 0)
        XCTAssertNil(r.add(.ramp, at: 100).completed)
        XCTAssertEqual(r.add(.ramp, at: 200).completed, .ramps)
        XCTAssertNil(r.add(.drop, at: 0).completed)
        XCTAssertNil(r.add(.drop, at: 0).completed)
        XCTAssertEqual(r.add(.dropsComplete, at: 0).completed, .tablets, "第三块石牌倒下 = 大奖那一下")
        XCTAssertEqual(r.add(.hole, at: 0).completed, .vortex)
        XCTAssertEqual(r.mission, .turntable, "1.3：第五个任务是转盘")
        XCTAssertNil(r.add(.spinner, at: 0).completed)
        XCTAssertNil(r.add(.spinner, at: 0).completed)
        XCTAssertEqual(r.add(.spinner, at: 0).completed, .turntable)
        XCTAssertEqual(r.mission, .bumpers, "轮完回到第一个")
        XCTAssertEqual(r.missionsDone, 5)
    }

    /// 1.3 下半场的分数：转盘 150、喷泉 300、中央机关突起 400、嘴 1500；点亮和救球本身不给分
    func test_lowerFieldEvents_points() {
        var r = RampTableRules()
        r.startTurn()
        XCTAssertEqual(r.add(.spinner, at: 0).points, 150)
        XCTAssertEqual(r.add(.fountain, at: 0).points, 300)
        XCTAssertEqual(r.add(.pop, at: 0).points, 400)
        XCTAssertEqual(r.add(.scoop, at: 0).points, 1500)
        XCTAssertEqual(r.add(.postLit, at: 0).points, 0)
        XCTAssertEqual(r.add(.postSave, at: 0).points, 0)
    }

    /// 机关当场送的金币：不加分、记进赢到的金币；没在打的时候不送
    func test_bonusCoin_countsAsWin() {
        var r = RampTableRules()
        XCTAssertEqual(r.add(.bonusCoin, at: 0).coins, 0)
        r.startTurn()
        let out = r.add(.bonusCoin, at: 0)
        XCTAssertEqual(out.coins, 1)
        XCTAssertEqual(out.points, 0)
        XCTAssertEqual(r.coinsWon, 1)
        XCTAssertEqual(r.bonusCoins, 1)
    }

    /// 两张台的存档分开
    func test_themes_separateSaves() {
        XCTAssertEqual(Set(PinballTheme.allCases.map(\.storeKey)).count, PinballTheme.allCases.count)
        XCTAssertEqual(PinballTheme.dinosaur.storeKey, "rampTable.rules.dino.v1", "恐龙台沿用第一版的键")
        XCTAssertEqual(PinballTheme.pharaoh.storeKey, "rampTable.rules.v1", "法老台沿用老存档")
    }

    /// 转盘的推力方向：沿切线（和半径垂直）、单位长度、逆时针
    func test_discTangent_perpendicularUnit() {
        for (dx, dz) in [(Float(0.5), Float(0)), (0, 0.5), (-0.3, 0.4), (0.2, -0.7)] {
            let t = RampTableScene.discTangent(dx: dx, dz: dz)
            XCTAssertEqual(t.0 * dx + t.1 * dz, 0, accuracy: 0.0001)
            XCTAssertEqual(hypot(t.0, t.1), 1, accuracy: 0.0001)
        }
        let t = RampTableScene.discTangent(dx: 1, dz: 0)
        XCTAssertEqual(t.0, 0, accuracy: 0.0001); XCTAssertEqual(t.1, 1, accuracy: 0.0001)
    }

    /// 存档：任务进度和统计能存能读；存下来的如果是打到一半的球，读回来时已经结束
    func test_store_roundTrip() {
        let defaults = UserDefaults(suiteName: "RampTableTests")!
        defaults.removePersistentDomain(forName: "RampTableTests")
        let store = RampTableStore(defaults: defaults)
        XCTAssertNil(store.load())
        var r = RampTableRules()
        r.startTurn()
        for _ in 0..<3 { r.add(.bumper, at: 0) }
        store.save(r)
        let back = store.load()
        XCTAssertEqual(back?.missionProgress, 3)
        XCTAssertEqual(back?.balls, 1)
        XCTAssertEqual(back?.turnActive, false)
    }

    /// 顶部摆片：绕中间角度左右各摆 0.5 弧度，2.3 秒一个来回
    func test_deflector_swingsAroundBase() {
        var lo = Float.infinity, hi = -Float.infinity
        for i in 0..<230 {
            let a = RampTableScene.deflectorAngle(at: Double(i) / 100)
            lo = min(lo, a); hi = max(hi, a)
        }
        XCTAssertEqual(lo, RampTableScene.deflectorBase - RampTableScene.deflectorSwing, accuracy: 0.01)
        XCTAssertEqual(hi, RampTableScene.deflectorBase + RampTableScene.deflectorSwing, accuracy: 0.01)
        XCTAssertEqual(RampTableScene.deflectorAngle(at: 0), RampTableScene.deflectorAngle(at: RampTableScene.deflectorPeriod), accuracy: 0.001)
    }

    func test_coins_floorAndCap() {
        XCTAssertEqual(RampTableRules.coins(forScore: RampTableRules.pointsPerCoin - 1), 0)
        XCTAssertEqual(RampTableRules.coins(forScore: RampTableRules.pointsPerCoin), 1)
        XCTAssertEqual(RampTableRules.coins(forScore: 10_000_000), RampTableRules.maxCoinsPerBall)
        XCTAssertEqual(RampTableRules.coins(forScore: -5), 0)
    }

    func test_endTurn_paysOnce_andNewTurnStartsFromZero() {
        var r = RampTableRules()
        r.startTurn()
        for _ in 0..<3 { r.add(.target, at: 0) }
        for _ in 0..<7 { r.add(.hole, at: 0) }
        XCTAssertEqual(r.score, 15500)
        let c = r.endTurn()
        XCTAssertEqual(c, 15500 / RampTableRules.pointsPerCoin)
        XCTAssertEqual(r.endTurn(), 0, "同一球不会结算两次")
        XCTAssertEqual(r.coinsWon, c)
        XCTAssertEqual(r.bestScore, 15500)
        r.startTurn()
        XCTAssertEqual(r.score, 0)
        XCTAssertEqual(r.balls, 2)
    }

    /// 钱包：发球扣 1 币，没币不发；打完按得分入账
    func test_game_spendsOnLaunch_andRefusesWhenBroke() {
        var coins = 1
        let wallet = CoinBounce.PachinkoWallet(balance: { coins }, spend: { n in guard coins >= n else { return false }; coins -= n; return true }, credit: { coins += $0 })
        let g = RampTableGame(wallet: wallet, store: nil)
        g.launchTapped()
        XCTAssertEqual(coins, 0)
        XCTAssertTrue(g.rules.turnActive)
        XCTAssertTrue(g.scene.turnPaid)
        g.launchTapped()
        XCTAssertEqual(coins, 0, "同一球再点发射不重复扣")
        g.settle()
        XCTAssertFalse(g.rules.turnActive)
        XCTAssertEqual(g.lastWin, 0)
        g.launchTapped()
        XCTAssertTrue(g.outOfCoins)
        XCTAssertFalse(g.rules.turnActive)
    }
}
