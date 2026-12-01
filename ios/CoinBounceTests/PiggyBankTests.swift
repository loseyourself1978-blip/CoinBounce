import XCTest
@testable import CoinBounce

/// v14 存钱罐：花掉的金币存 1%，最多 100 枚；存到 10 枚以上每天能砸一次
final class PiggyBankTests: XCTestCase {
    private var defaults: UserDefaults!
    private var credited: [Int] = []

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: "PiggyBankTests")!
        defaults.removePersistentDomain(forName: "PiggyBankTests")
        credited = []
    }

    private func bank() -> PiggyBank { PiggyBank(defaults: defaults, key: "t", credit: { [weak self] in self?.credited.append($0) }) }
    private func day(_ d: Int, hour: Int = 12) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: d, hour: hour))!
    }

    func test_savesOnePercent_andKeepsFractions() {
        let b = bank()
        b.add(spent: 1)
        XCTAssertEqual(b.cents, 1)
        XCTAssertEqual(b.coins, 0, "不到 1 枚不算")
        b.add(spent: 99)
        XCTAssertEqual(b.coins, 1)
        b.add(spent: 0)
        b.add(spent: -5)
        XCTAssertEqual(b.cents, 100)
        XCTAssertEqual(bank().cents, 100, "存在本机，重开还在")
    }

    func test_capsAtOneHundredCoins() {
        let b = bank()
        b.add(spent: 1_000_000)
        XCTAssertEqual(b.coins, PiggyBank.capCoins)
        XCTAssertEqual(PiggyBank.capCoins, 100)
        XCTAssertTrue(b.isFull)
        b.add(spent: 500)
        XCTAssertEqual(b.coins, PiggyBank.capCoins, "满了不再涨")
    }

    func test_break_needsMinimum_oncePerDay_keepsRemainder() {
        let b = bank()
        b.add(spent: 995)                      // 9.95 枚
        XCTAssertFalse(b.canBreak(now: day(1)))
        XCTAssertEqual(b.breakOpen(now: day(1)), 0, "不到 10 枚砸不开")
        XCTAssertTrue(credited.isEmpty)
        b.add(spent: 50)                       // 10.45 枚
        XCTAssertTrue(b.canBreak(now: day(1)))
        XCTAssertEqual(b.breakOpen(now: day(1)), 10)
        XCTAssertEqual(credited, [10])
        XCTAssertEqual(b.cents, 45, "零头留着")
        b.add(spent: 5000)                     // 再存 50 枚
        XCTAssertTrue(b.brokenToday(now: day(1, hour: 23)))
        XCTAssertEqual(b.breakOpen(now: day(1, hour: 23)), 0, "一天只能砸一次")
        XCTAssertEqual(b.breakOpen(now: day(2, hour: 0)), 50, "第二天又能砸")
        XCTAssertEqual(credited, [10, 50])
        XCTAssertTrue(bank().brokenToday(now: day(2)), "哪天砸过也存在本机")
    }

    /// 付费砸罐：罐里整枚的两倍，最少 300；不看今天免费砸过没有，也不占免费的那一次；零头留着
    func test_paidBreak_doublesWithMinimum_andKeepsFreeBreak() {
        let b = bank()
        b.add(spent: 4550)                     // 45.5 枚
        XCTAssertEqual(b.paidPayout, PiggyBank.paidMinimum, "两倍才 90，给保底 300")
        XCTAssertEqual(b.paidBreak(), 300)
        XCTAssertEqual(credited, [300])
        XCTAssertEqual(b.cents, 50)
        XCTAssertFalse(b.brokenToday(now: day(1)), "不占免费的那一次")
        b.cents_forTesting(20_000)             // 200 枚
        XCTAssertEqual(b.paidPayout, 400)
        XCTAssertEqual(b.paidBreak(), 400)
        XCTAssertEqual(b.coins, 0)
    }

    /// hj 12-01：整体投币 / 出币比例要略低于 1。推币机的设计返还率加上存钱罐的比例，仍然低于 1
    func test_totalReturn_withPiggyBank_staysBelowOne() {
        let base = BossPlan.ko50per2000.analyticReturn
        XCTAssertGreaterThan(base, 0.95)
        XCTAssertLessThan(base + Double(PiggyBank.centsPerCoin) / 100, 1.0)
    }
}
