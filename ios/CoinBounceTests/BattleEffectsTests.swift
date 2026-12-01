import XCTest
@testable import CoinBounce

// ============================================================
// MARK: - 战斗区、特殊金币、中奖金币雨
// ============================================================

final class BattleEffectsTests: XCTestCase {
    var state: GameState!
    private var originalRandom: (() -> Double)!

    override func setUp() {
        super.setUp()
        state = GameState.shared
        state.saveStore = SaveStore(defaults: UserDefaults(suiteName: "BattleEffectsTests")!, key: "BattleEffectsTests.SaveData")
        state.saveStore.clear()
        state.resetForTesting()
        state.availableCoins = 100
        state.pendingDrops.removeAll()
        state.pendingCoinRain = 0
        state.bossHealth = 1
        originalRandom = state.randomUnit
    }

    override func tearDown() {
        state.randomUnit = originalRandom
        state.onCoinToPusher = nil
        state.bossHealth = 1
        state.pendingCoinRain = 0
        state.clearRewardQueueForTesting()
        super.tearDown()
    }

    // MARK: 特殊金币
    func test_dropCoin_specialWhenRandomBelowChance() {
        state.randomUnit = { 0 }
        state.dropCoin()
        XCTAssertTrue(state.pendingDrops.last!.isSpecial)
        state.randomUnit = { 0.99 }
        state.dropCoin()
        XCTAssertFalse(state.pendingDrops.last!.isSpecial)
    }

    func test_specialFlag_passesToPusher() {
        var flags: [Bool] = []
        state.onCoinToPusher = { _, _, special in flags.append(special) }
        state.coinReachedPusher(x: state.layout.centerX, isSpecial: true)
        state.coinReachedPusher(x: state.layout.centerX)
        XCTAssertEqual(flags, [true, false])
    }

    /// v12.0：掉下来的那一枚入账，特殊金币多出来的部分变成奖励金币从顶部落下
    func test_specialCoinFallingOff_paysMore() {
        let before = state.availableCoins
        state.coinFellOffPusher(isSpecial: true)
        XCTAssertEqual(state.availableCoins, before + GameConstants.bedDropReward)
        XCTAssertEqual(state.pendingRewardDrops, GameConstants.specialCoinReward - GameConstants.bedDropReward)
        state.coinFellOffPusher()
        XCTAssertEqual(state.availableCoins, before + 2 * GameConstants.bedDropReward)
        XCTAssertEqual(state.pendingRewardDrops, GameConstants.specialCoinReward - GameConstants.bedDropReward, "普通金币没有额外奖励")
    }

    // MARK: 战斗区
    func test_coinThroughBattle_attacksAndDamagesBoss() {
        let t0 = Date()
        let attacks = state.warriorAttackCount
        state.coinCrossedBattle(now: t0)
        XCTAssertEqual(state.warriorAttackCount, attacks + 1)
        XCTAssertEqual(state.bossHealth, 1 - GameConstants.bossDamagePerHit, accuracy: 1e-9)
    }

    func test_attackCooldown_limitsRapidHits() {
        let t0 = Date()
        state.coinCrossedBattle(now: t0)
        state.coinCrossedBattle(now: t0.addingTimeInterval(GameConstants.battleAttackCooldown / 2))
        XCTAssertEqual(state.bossHealth, 1 - GameConstants.bossDamagePerHit, accuracy: 1e-9, "冷却时间内不重复攻击")
        state.coinCrossedBattle(now: t0.addingTimeInterval(GameConstants.battleAttackCooldown * 1.1))
        XCTAssertEqual(state.bossHealth, 1 - 2 * GameConstants.bossDamagePerHit, accuracy: 1e-9)
    }

    func test_bossKO_thenRevives() throws {
        var t = Date()
        let kos = state.bossDefeatedCount
        let coinsBefore = state.availableCoins
        let hitsNeeded = Int(ceil(1 / GameConstants.bossDamagePerHit))
        for _ in 0..<hitsNeeded {
            state.coinCrossedBattle(now: t)
            t = t.addingTimeInterval(GameConstants.battleAttackCooldown * 1.1)
        }
        XCTAssertEqual(state.bossHealth, 0)
        XCTAssertEqual(state.bossDefeatedCount, kos + 1)
        XCTAssertEqual(state.availableCoins, coinsBefore, "v12.0：KO 奖励不直接入账")
        XCTAssertEqual(state.pendingRewardDrops, GameConstants.bossKOReward, "KO 奖励变成金币从顶部落下")
        state.coinCrossedBattle(now: t)
        XCTAssertEqual(state.bossDefeatedCount, kos + 1, "KO 期间不再计算")
        // v12.2：K.O. 过场。不到 2 秒不能跳过；之后点一下，BOSS 立刻满血，过场接到「复位」那一段
        let start = try XCTUnwrap(state.koSequenceStart, "K.O. 后开始过场")
        XCTAssertFalse(state.skipKOSequence(now: start.addingTimeInterval(1.0)), "不到 2 秒不能跳过")
        XCTAssertEqual(state.bossHealth, 0)
        XCTAssertTrue(state.skipKOSequence(now: start.addingTimeInterval(2.5)))
        XCTAssertEqual(state.bossHealth, 1, "跳过后满血复活")
        XCTAssertFalse(state.skipKOSequence(now: start.addingTimeInterval(2.6)), "已经在复位，不能再跳")
        XCTAssertEqual(state.pendingRewardDrops, GameConstants.bossKOReward, "跳过不影响 +50")
        let ended = expectation(description: "sequence ends")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { ended.fulfill() }
        wait(for: [ended], timeout: 5)
        XCTAssertNil(state.koSequenceStart, "复位 1 秒后过场结束")
    }

    // MARK: 金币雨与飞字
    func test_bigFloatingScore_isMarkedBig() {
        state.floatingScores.removeAll()
        state.addFloatingScore(text: "+500", x: 0, y: 0, color: .yellow, big: true)
        XCTAssertTrue(state.floatingScores.last!.big)
    }

    // MARK: 下落不旋转
    func test_fallingCoins_neverRotateOrFlip() {
        let scene = DropFieldScene(gameState: state)
        scene.apply(layout: state.layout)
        state.randomUnit = { 0 }   // 包含特殊金币
        for _ in 0..<5 { state.dropCoin() }
        state.pendingCoinRain = 6
        var t: TimeInterval = 1
        for _ in 0..<30 {
            scene.update(t)
            t += 1.0 / 60
            for node in scene.fallingCoinNodes {
                XCTAssertEqual(node.xScale, 1, "下落中不翻转")
                XCTAssertEqual(node.zRotation, 0, "下落中不旋转")
                XCTAssertEqual(node.physicsBody?.allowsRotation, false)
            }
        }
        XCTAssertGreaterThan(scene.fallingCoinNodes.count, 0)
    }

    // MARK: v14 大奖币塔
    /// 币塔从排队的奖励金币里拿：最多 jackpotTowerCoins 枚，拿走多少、队列就少多少，一枚不多一枚不少；
    /// 没接 3D 场景、排队的太少、台面已经挤了，都不放塔（还是一枚一枚落）
    func test_rewardTower_takesFromQueue_andNeverCreatesCoins() {
        let saved = state.onRewardTower
        defer { state.onRewardTower = saved }
        state.clearRewardQueueForTesting()
        state.onRewardTower = nil
        state.payReward(200, source: .jackpot)
        XCTAssertEqual(state.releaseRewardTower(), 0, "没接 3D 场景不放")
        XCTAssertEqual(state.pendingRewardDrops, 200)
        var got: [Int] = []
        state.onRewardTower = { got.append($0) }
        let before = state.rewardDropsReleased
        XCTAssertEqual(state.releaseRewardTower(), GameConstants.jackpotTowerCoins)
        XCTAssertEqual(got, [GameConstants.jackpotTowerCoins])
        XCTAssertEqual(state.pendingRewardDrops, 200 - GameConstants.jackpotTowerCoins)
        XCTAssertEqual(state.rewardDropsReleased, before + GameConstants.jackpotTowerCoins)
        state.clearRewardQueueForTesting()
        state.payReward(4, source: .jackpot)
        XCTAssertEqual(state.releaseRewardTower(), 0, "不到 6 枚码不成塔")
        XCTAssertEqual(state.pendingRewardDrops, 4)
    }

    /// 三摞靠在一起、一层三枚、一层比一层高一个币厚，互相不重叠
    func test_towerPositions_threeStacks_noOverlap() {
        let r: Float = 0.42, t: Float = 0.1
        let ps = PusherScene3D.towerPositions(count: 30, radius: r, thickness: t, centerZ: -30, dropHeight: 2)
        XCTAssertEqual(ps.count, 30)
        XCTAssertEqual(ps[0].y, 2 + t / 2, accuracy: 1e-5)
        XCTAssertEqual(ps[29].y - ps[0].y, 9 * (t + 0.004), accuracy: 1e-4)
        for i in 0..<3 { for j in (i + 1)..<3 {
            XCTAssertGreaterThanOrEqual(hypot(ps[i].x - ps[j].x, ps[i].z - ps[j].z), 2 * r, "同一层的两枚不重叠")
        } }
        XCTAssertEqual(ps[3].x, ps[0].x, accuracy: 1e-6, "上一层正对着下一层")
        XCTAssertTrue(PusherScene3D.towerPositions(count: 0, radius: r, thickness: t, centerZ: 0, dropHeight: 1).isEmpty)
    }
}
