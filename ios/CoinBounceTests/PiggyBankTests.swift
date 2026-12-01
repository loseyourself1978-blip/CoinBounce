import XCTest
@testable import CoinBounce

/// v14 存钱罐：花掉的金币存 5%，最多 200 枚；存到 20 枚以上每天能砸一次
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

    func test_savesFivePercent_andKeepsFractions() {
        let b = bank()
        b.add(spent: 1)
        XCTAssertEqual(b.cents, 5)
        XCTAssertEqual(b.coins, 0, "不到 1 枚不算")
        b.add(spent: 19)
        XCTAssertEqual(b.coins, 1)
        b.add(spent: 0)
        b.add(spent: -5)
        XCTAssertEqual(b.cents, 100)
        XCTAssertEqual(bank().cents, 100, "存在本机，重开还在")
    }

    func test_capsAtTwoHundredCoins() {
        let b = bank()
        b.add(spent: 100_000)
        XCTAssertEqual(b.coins, PiggyBank.capCoins)
        XCTAssertTrue(b.isFull)
        b.add(spent: 500)
        XCTAssertEqual(b.coins, PiggyBank.capCoins, "满了不再涨")
    }

    func test_break_needsMinimum_oncePerDay_keepsRemainder() {
        let b = bank()
        b.add(spent: 399)                      // 19.95 枚
        XCTAssertFalse(b.canBreak(now: day(1)))
        XCTAssertEqual(b.breakOpen(now: day(1)), 0, "不到 20 枚砸不开")
        XCTAssertTrue(credited.isEmpty)
        b.add(spent: 10)                       // 20.45 枚
        XCTAssertTrue(b.canBreak(now: day(1)))
        XCTAssertEqual(b.breakOpen(now: day(1)), 20)
        XCTAssertEqual(credited, [20])
        XCTAssertEqual(b.cents, 45, "零头留着")
        b.add(spent: 1000)                     // 再存 50 枚
        XCTAssertTrue(b.brokenToday(now: day(1, hour: 23)))
        XCTAssertEqual(b.breakOpen(now: day(1, hour: 23)), 0, "一天只能砸一次")
        XCTAssertEqual(b.breakOpen(now: day(2, hour: 0)), 50, "第二天又能砸")
        XCTAssertEqual(credited, [20, 50])
        XCTAssertTrue(bank().brokenToday(now: day(2)), "哪天砸过也存在本机")
    }
}
