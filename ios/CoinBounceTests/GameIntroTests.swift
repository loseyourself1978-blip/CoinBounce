import XCTest
@testable import CoinBounce

final class GameIntroTests: XCTestCase {
    func testEveryPlayableGameHasAnIntro() {
        for s in [AppRouter.Screen.pusher, .pinball, .slots, .roulette] {
            XCTAssertNotNil(GameIntro.content(for: s), s.rawValue)
        }
        XCTAssertNil(GameIntro.content(for: .lobby))
    }

    func testShownOncePerGame() {
        let d = UserDefaults(suiteName: "intro-test-\(UUID().uuidString)")!
        XCTAssertTrue(GameIntro.shouldShow(.pinball, defaults: d, arguments: [], environment: [:]))
        GameIntro.markSeen(.pinball, defaults: d)
        XCTAssertFalse(GameIntro.shouldShow(.pinball, defaults: d, arguments: [], environment: [:]))
        XCTAssertTrue(GameIntro.shouldShow(.slots, defaults: d, arguments: [], environment: [:]))
        XCTAssertFalse(GameIntro.shouldShow(.lobby, defaults: d, arguments: [], environment: [:]))
    }

    func testSuppressedForAutomationAndDebugLaunches() {
        let d = UserDefaults(suiteName: "intro-test-\(UUID().uuidString)")!
        XCTAssertFalse(GameIntro.shouldShow(.pusher, defaults: d, arguments: ["-startPusher"], environment: [:]))
        XCTAssertFalse(GameIntro.shouldShow(.pusher, defaults: d, arguments: ["-debugReward"], environment: [:]))
        XCTAssertFalse(GameIntro.shouldShow(.pusher, defaults: d, arguments: [], environment: ["XCTestConfigurationFilePath": "x"]))
        XCTAssertTrue(GameIntro.shouldShow(.pusher, defaults: d, arguments: ["-startPusher", "-showIntro"], environment: [:]))
    }

    func testIntroStringsAreTranslated() throws {
        let url = try XCTUnwrap(Bundle(for: GameState.self).url(forResource: "Localizable", withExtension: "strings", subdirectory: nil, localization: "ja"))
        let table = try XCTUnwrap(NSDictionary(contentsOf: url) as? [String: String])
        for s in [AppRouter.Screen.pusher, .pinball, .slots, .roulette] {
            let c = try XCTUnwrap(GameIntro.content(for: s))
            for k in [c.title, c.how, c.win, GameIntro.use] { XCTAssertNotNil(table[k], k) }
        }
    }
}
