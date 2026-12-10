import XCTest
@testable import CoinBounce

final class TrackDeepLinkTests: XCTestCase {
    func testDeepLinkTargets() {
        XCTAssertEqual(DeepLink.screen(for: URL(string: "coinwarrior://pinball")!), .pinball)
        XCTAssertEqual(DeepLink.screen(for: URL(string: "coinwarrior://slots")!), .slots)
        XCTAssertEqual(DeepLink.screen(for: URL(string: "coinwarrior://pusher")!), .pusher)
        XCTAssertEqual(DeepLink.screen(for: URL(string: "coinwarrior://roulette")!), .roulette)
        XCTAssertEqual(DeepLink.screen(for: URL(string: "coinwarrior://event")!), .lobby)
        XCTAssertEqual(DeepLink.screen(for: URL(string: "COINWARRIOR://Pinball")!), .pinball)
        XCTAssertEqual(DeepLink.screen(for: URL(string: "coinwarrior://whatever")!), .lobby)
        XCTAssertNil(DeepLink.screen(for: URL(string: "https://example.com/pinball")!))
    }

    func testAnalyticsNeverRunsInTestsOrDebugOrAutomation() {
        XCTAssertFalse(Track.enabled)   // 测试宿主里一定是关的
        XCTAssertTrue(Track.isAutomated([], env: ["XCTestConfigurationFilePath": "x"], debugBuild: false))
        XCTAssertTrue(Track.isAutomated([], env: [:], debugBuild: true))
        XCTAssertFalse(Track.isAutomated(["-trackauto"], env: [:], debugBuild: true))
        XCTAssertTrue(Track.isAutomated(["-autoplayLite"], env: [:], debugBuild: false))
        XCTAssertTrue(Track.isAutomated(["-debugNoAds"], env: [:], debugBuild: false))
        XCTAssertTrue(Track.isAutomated(["-pinballDemo"], env: [:], debugBuild: false))
        XCTAssertFalse(Track.isAutomated([], env: [:], debugBuild: false))   // 正式版正常启动：发
    }

    func testProductNameIsShortened() {
        XCTAssertEqual(Track.shortProduct("com.coinbounce.CoinBounce.coins500"), "coins500")
        XCTAssertEqual(Track.shortProduct("premium"), "premium")
    }
}
