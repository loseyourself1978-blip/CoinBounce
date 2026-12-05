import XCTest
@testable import CoinBounce

final class PrizeAlbumTests: XCTestCase {
    private var paid = 0
    private func make(_ name: String = UUID().uuidString) -> (PrizeAlbum, UserDefaults) {
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return (PrizeAlbum(defaults: d, credit: { [weak self] n in self?.paid += n }), d)
    }

    func test_newCardPaysOnce() {
        let (a, _) = make()
        XCTAssertEqual(a.collect(.caishen), PrizeAlbum.coinsPerCard)
        XCTAssertEqual(a.collect(.caishen), 0, "同一张卡第二次不再给")
        XCTAssertEqual(paid, PrizeAlbum.coinsPerCard)
        XCTAssertEqual(a.owned, [.caishen])
        XCTAssertEqual(a.justCollected, .caishen)
    }

    func test_completeBonusPaidExactlyOnce() {
        let (a, _) = make()
        a.collect(AlbumCard.allCases)
        XCTAssertTrue(a.isComplete)
        XCTAssertEqual(paid, AlbumCard.allCases.count * PrizeAlbum.coinsPerCard + PrizeAlbum.completeBonus)
        a.collect(AlbumCard.allCases)
        XCTAssertEqual(paid, AlbumCard.allCases.count * PrizeAlbum.coinsPerCard + PrizeAlbum.completeBonus)
    }

    /// 图鉴一共最多发多少币：是一次性的小数目，不会改变长期出币比例
    func test_totalPayoutIsSmallAndBounded() {
        XCTAssertEqual(AlbumCard.allCases.count, 12)
        XCTAssertLessThanOrEqual(AlbumCard.allCases.count * PrizeAlbum.coinsPerCard + PrizeAlbum.completeBonus, 600)
    }

    func test_persistsAcrossLaunches() {
        let name = UUID().uuidString
        let (a, d) = make(name)
        a.collect([.wukong, .pharaoh])
        let b = PrizeAlbum(defaults: d, credit: { _ in })
        XCTAssertEqual(b.owned, [.wukong, .pharaoh])
        XCTAssertEqual(b.unseen, [.wukong, .pharaoh])
        b.markSeen()
        XCTAssertTrue(PrizeAlbum(defaults: d, credit: { _ in }).unseen.isEmpty)
    }

    func test_slotCards() {
        XCTAssertEqual(AlbumCard.slots(theme: .caishen, tier: 0), [.caishen])
        XCTAssertEqual(AlbumCard.slots(theme: .wukong, tier: 1), [.wukong, .staff])
        XCTAssertEqual(AlbumCard.slots(theme: .athena, tier: 3), [.athena, .shield])
    }

    func test_bossCards() {
        let (a, _) = make()
        a.bossDefeated(total: 1)
        XCTAssertEqual(a.owned, [.king])
        a.bossDefeated(total: PrizeAlbum.bossGoal)
        XCTAssertEqual(a.owned, [.king, .boss])
    }

    func test_festivalCardOnlyAtChristmas() {
        let (a, _) = make()
        a.visit(festival: .none); a.visit(festival: .newYear)
        XCTAssertTrue(a.owned.isEmpty)
        a.visit(festival: .christmas)
        XCTAssertEqual(a.owned, [.festival])
    }

    func test_disabledAlbumDoesNothing() {
        let d = UserDefaults(suiteName: UUID().uuidString)!
        let a = PrizeAlbum(enabled: false, defaults: d, credit: { [weak self] n in self?.paid += n })
        XCTAssertEqual(a.collect(.queen), 0)
        XCTAssertTrue(a.owned.isEmpty)
        XCTAssertEqual(paid, 0)
    }

    func test_everyCardHasArtAndText() {
        for c in AlbumCard.allCases {
            XCTAssertNotNil(UIImage(named: c.image), c.rawValue)
            XCTAssertFalse(c.title.isEmpty); XCTAssertFalse(c.hint.isEmpty)
        }
    }
}
