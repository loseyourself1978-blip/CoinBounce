import Foundation

/// v1.2.1 链接入口：coinwarrior://pinball、coinwarrior://slots、coinwarrior://pusher、coinwarrior://roulette、
/// coinwarrior://event（App Store 活动卡片用，回到大厅看节日布置）。认不出的一律回大厅。
enum DeepLink {
    static let scheme = "coinwarrior"

    static func screen(for url: URL) -> AppRouter.Screen? {
        guard url.scheme?.lowercased() == scheme else { return nil }
        let name = (url.host ?? url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))).lowercased()
        switch name {
        case "pinball": return .pinball
        case "slots": return .slots
        case "pusher": return .pusher
        case "roulette": return .roulette
        default: return .lobby     // event、lobby 和其他
        }
    }
}
