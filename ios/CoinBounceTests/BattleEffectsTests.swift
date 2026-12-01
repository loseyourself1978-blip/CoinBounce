import XCTest
import SceneKit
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
    /// 层数：6–9 层，每层一排，从 5 枚宽收到 1 枚宽（20 / 23 / 26 / 29 枚）；抽层数的机会 40% / 30% / 20% / 10%
    func test_towerLayers_andCoinCounts() {
        XCTAssertEqual(GameConstants.towerWidths(layers: 6), [5, 5, 4, 3, 2, 1])
        XCTAssertEqual(GameConstants.towerWidths(layers: 9), [5, 5, 4, 4, 3, 3, 2, 2, 1])
        XCTAssertEqual(GameConstants.jackpotTowerLayerRange.map { GameConstants.towerCoins(layers: $0) }, [20, 23, 26, 29])
        for n in GameConstants.jackpotTowerLayerRange {
            let w = GameConstants.towerWidths(layers: n)
            XCTAssertEqual(w.count, n)
            XCTAssertEqual(w.last, 1, "顶上只有一枚宽")
            for k in 1..<n { XCTAssertTrue(w[k] == w[k - 1] || w[k] == w[k - 1] - 1, "一层最多收窄一枚，上面的才压得住") }
        }
        XCTAssertEqual([0, 0.39, 0.4, 0.69, 0.7, 0.89, 0.9, 0.999].map { GameConstants.towerLayers(roll: $0) }, [6, 6, 7, 7, 8, 8, 9, 9])
    }

    /// 币塔和塔顶玩偶押的奖金都从排队的奖励金币里拿，一枚不多一枚不少；玩偶掉下去时押的那份原数还回队列
    func test_rewardTower_takesFromQueue_andPrizeGivesItBack() {
        let saved = state.onRewardTower
        defer { state.onRewardTower = saved; UserDefaults.standard.removeObject(forKey: "pusher.prizeHeld") }
        UserDefaults.standard.removeObject(forKey: "pusher.prizeHeld")
        state.clearRewardQueueForTesting()
        state.onRewardTower = nil
        state.payReward(300, source: .jackpot)
        XCTAssertEqual(state.releaseRewardTower(), 0, "没接 3D 场景不放")
        XCTAssertEqual(state.pendingRewardDrops, 300)
        var got: [(Int, Int?)] = []
        state.onRewardTower = { got.append(($0, $1)) }
        state.randomUnit = { 0.95 }          // 抽到 9 层
        let prize = GameConstants.jackpotPrizeCoins
        XCTAssertEqual(state.releaseRewardTower(), 9)
        state.towerPlaced(layers: 9)
        XCTAssertEqual(state.towerAnnouncement, 9)
        XCTAssertEqual(got.count, 1)
        XCTAssertEqual(got[0].0, 9)
        XCTAssertNil(got[0].1, "不带玩偶（hj 12-01）")
        XCTAssertEqual(state.pendingRewardDrops, 300 - 29)
        XCTAssertEqual(state.prizeHeld, 0)
        // 上一个玩偶还在：第二座塔不带玩偶
        state.randomUnit = { 0.1 }           // 6 层
        XCTAssertEqual(state.releaseRewardTower(), 6)
        XCTAssertNil(got[1].1)
        XCTAssertEqual(state.pendingRewardDrops, 300 - 29 - 20)
        // 装过带玩偶那几版的手机上可能还押着 50 枚：原数还回来，只还一次
        UserDefaults.standard.set(prize, forKey: "pusher.prizeHeld")
        state.prizeDropped()
        XCTAssertEqual(state.prizeHeld, 0)
        XCTAssertEqual(state.pendingRewardDrops, 300 - 29 - 20 + prize)
        state.prizeDropped()
        XCTAssertEqual(state.pendingRewardDrops, 300 - 29 - 20 + prize, "只还一次")
        state.clearRewardQueueForTesting()
        state.payReward(19, source: .jackpot)
        XCTAssertEqual(state.releaseRewardTower(), 0, "不够一座塔就不放")
        XCTAssertEqual(state.pendingRewardDrops, 19)
        // 台面挤的时候（放币变慢）塔照样摆
        state.clearRewardQueueForTesting()
        state.payReward(100, source: .jackpot)
        state.tableCountProvider = { GameConstants.crowdedThreshold + 20 }
        defer { state.tableCountProvider = nil }
        state.refreshCrowdingForTesting()
        XCTAssertTrue(state.dropCrowded)
        XCTAssertEqual(state.releaseRewardTower(), 6)
    }

    /// 阶梯形金字塔：每层一排、同一层互相不重叠；窄一枚的那层错开半枚，压在下面两枚的接缝上；整座塔放得进一个推板行程
    func test_towerPositions_steppedWall() {
        let r: Float = 0.435, t: Float = 0.06
        for layers in GameConstants.jackpotTowerLayerRange {
            XCTAssertEqual(PusherScene3D.towerPositions(layers: layers, radius: r, thickness: t, base: SCNVector3Zero).count, GameConstants.towerCoins(layers: layers))
        }
        let ps = PusherScene3D.towerPositions(layers: 9, radius: r, thickness: t, base: SCNVector3(0, 0, -37))
        let bottom = ps.filter { $0.layer == 0 }.map(\.position)
        XCTAssertEqual(bottom.count, 5)
        for i in 0..<bottom.count { for j in (i + 1)..<bottom.count {
            XCTAssertGreaterThanOrEqual(max(abs(bottom[i].x - bottom[j].x), abs(bottom[i].z - bottom[j].z)), 2 * r, "同一层的两枚不重叠")
        } }
        XCTAssertEqual(ps.first!.position.y, t / 2, accuracy: 1e-5, "最底下一层直接踩在台面上")
        XCTAssertEqual(ps.last!.position.y - ps.first!.position.y, 8 * (t + 0.003), accuracy: 1e-4, "一共 9 层")
        let third = ps.filter { $0.layer == 2 }.map(\.position.x).sorted()      // 4 枚宽的那层
        XCTAssertEqual(third.first!, -1.5 * r * 2.04, accuracy: 1e-5, "比下面窄一枚：错开半枚")
        XCTAssertEqual(ps.last!.position.x, 0, accuracy: 1e-6)
        let depth = (ps.map(\.position.z).max()! - ps.map(\.position.z).min()!) + 2 * r
        XCTAssertLessThan(depth, 2.2, "前后放得进一个推板行程（约 2.2）")
    }

    /// 大奖以后金币雨先压着，塔摆好才下
    func test_rewardRain_heldUntilTowerPlaced() {
        let saved = state.onRewardTower
        defer { state.onRewardTower = saved; UserDefaults.standard.removeObject(forKey: "pusher.prizeHeld") }
        XCTAssertNil(state.rewardHoldUntil)
        state.onRewardTower = { _, _ in }
        state.towerPlaced(layers: 6)
        XCTAssertNil(state.rewardHoldUntil, "塔摆好：放开")
    }
}
