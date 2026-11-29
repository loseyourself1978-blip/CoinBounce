import XCTest
@testable import CoinBounce

/// v14 新弹珠台的规则：计分、连上坡道的倍数、换金币
final class RampTableTests: XCTestCase {
    func test_noPoints_beforeTurnStarts() {
        var r = RampTableRules()
        XCTAssertEqual(r.add(.bumper, at: 0), 0)
        XCTAssertEqual(r.endTurn(), 0, "没开始的一球结算不给币")
        XCTAssertEqual(r.balls, 0)
    }

    func test_points_perEvent() {
        var r = RampTableRules()
        r.startTurn()
        XCTAssertEqual(r.add(.bumper, at: 0), 100)
        XCTAssertEqual(r.add(.sling, at: 0), 10)
        XCTAssertEqual(r.add(.drop, at: 0), 300)
        XCTAssertEqual(r.add(.target, at: 0), 500)
        XCTAssertEqual(r.add(.hole, at: 0), 2000)
        XCTAssertEqual(r.add(.dropsComplete, at: 0), 5000)
        XCTAssertEqual(r.add(.ballSaved, at: 0), 0)
        XCTAssertEqual(r.score, 7910)
        XCTAssertEqual(r.jackpots, 1)
    }

    func test_rampCombo_buildsWithinWindow_capsAtThree_resetsAfter() {
        var r = RampTableRules()
        r.startTurn()
        XCTAssertEqual(r.add(.ramp, at: 0), 1000)
        XCTAssertEqual(r.add(.ramp, at: 5), 2000)
        XCTAssertEqual(r.add(.ramp, at: 12), 3000)
        XCTAssertEqual(r.add(.ramp, at: 15), 3000, "最多 3 倍")
        XCTAssertEqual(r.add(.ramp, at: 15 + RampTableRules.rampComboWindow + 0.1), 1000, "隔太久从头算")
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
        for _ in 0..<3 { r.add(.dropsComplete, at: 0) }
        let c = r.endTurn()
        XCTAssertEqual(c, 15000 / RampTableRules.pointsPerCoin)
        XCTAssertEqual(r.endTurn(), 0, "同一球不会结算两次")
        XCTAssertEqual(r.coinsWon, c)
        XCTAssertEqual(r.bestScore, 15000)
        r.startTurn()
        XCTAssertEqual(r.score, 0)
        XCTAssertEqual(r.balls, 2)
    }

    /// 钱包：发球扣 1 币，没币不发；打完按得分入账
    func test_game_spendsOnLaunch_andRefusesWhenBroke() {
        var coins = 1
        let wallet = CoinBounce.PachinkoWallet(balance: { coins }, spend: { n in guard coins >= n else { return false }; coins -= n; return true }, credit: { coins += $0 })
        let g = RampTableGame(wallet: wallet)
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
