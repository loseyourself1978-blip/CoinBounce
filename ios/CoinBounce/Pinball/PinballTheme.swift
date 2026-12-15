import SwiftUI
import UIKit

// MARK: - 1.3 弹珠台主题（hj 12-15：像老虎机一样多主题；先恐龙，再太空、萌宠）
/// 同一张台子的布局和物理，换图、换中央机关造型、换吞球的头、换喷泉颜色和音乐
enum PinballTheme: String, CaseIterable, Identifiable, Codable {
    case pharaoh, dinosaur, space, pets
    var id: String { rawValue }

    var title: String {
        switch self {
        case .pharaoh: return String(localized: "PHARAOH PINBALL")
        case .dinosaur: return String(localized: "DINO PINBALL")
        case .space: return String(localized: "SPACE PINBALL")
        case .pets: return String(localized: "PET PARK PINBALL")
        }
    }

    var tagline: String {
        switch self {
        case .pharaoh: return String(localized: "Pyramids, the vortex and the golden mask")
        case .dinosaur: return String(localized: "Volcano, geysers and a hungry T-rex")
        case .space: return String(localized: "Rocket launches, comets and a hungry alien")
        case .pets: return String(localized: "Bouncing dog house, bubbles and a hungry kitty")
        }
    }

    /// 图片名的前缀：PinballPharaohField、PinballDinoField、PinballSpaceField、PinballPetsField…
    private var art: String {
        switch self {
        case .pharaoh: return "Pharaoh"
        case .dinosaur: return "Dino"
        case .space: return "Space"
        case .pets: return "Pets"
        }
    }
    /// 台面、背板、坡道面的图
    var fieldImage: String { "Pinball\(art)Field" }
    var backdropImage: String { "Pinball\(art)Backdrop" }
    var rampImage: String { "Pinball\(art)Ramp" }
    /// 吞球的头：闭嘴 / 张嘴两张透明图（图没到时用立体造型代替）
    var mouthClosedImage: String { "Pinball\(art)MouthClosed" }
    var mouthOpenImage: String { "Pinball\(art)MouthOpen" }
    /// 图到齐了才在选台画面里出现（正式版不会出现没图的台）
    var hasArt: Bool { UIImage(named: fieldImage) != nil && UIImage(named: backdropImage) != nil }

    /// 背景音乐（nil = 用大厅那首）
    var musicFile: String? {
        switch self {
        case .pharaoh: return nil
        case .dinosaur: return "bgm_dino"
        case .space: return "bgm_space"
        case .pets: return "bgm_pets"
        }
    }

    /// 台面图没到时的底色
    var fieldColor: UIColor {
        switch self {
        case .pharaoh: return UIColor(red: 0.08, green: 0.1, blue: 0.3, alpha: 1)
        case .dinosaur: return UIColor(red: 0.06, green: 0.25, blue: 0.1, alpha: 1)
        case .space: return UIColor(red: 0.04, green: 0.03, blue: 0.18, alpha: 1)
        case .pets: return UIColor(red: 0.55, green: 0.85, blue: 0.6, alpha: 1)
        }
    }

    /// 喷泉 / 间歇泉 / 彗星 / 泡泡的颜色
    var fountainColor: UIColor {
        switch self {
        case .pharaoh: return UIColor(red: 0.2, green: 0.95, blue: 1, alpha: 1)
        case .dinosaur: return UIColor(red: 0.55, green: 1, blue: 0.75, alpha: 1)
        case .space: return UIColor(red: 0.7, green: 0.5, blue: 1, alpha: 1)
        case .pets: return UIColor(red: 0.75, green: 0.9, blue: 1, alpha: 1)
        }
    }
    /// 两个喷泉底座的颜色（对比要强，hj：立靶不明显）
    var fountainPadColors: [UIColor] {
        switch self {
        case .pharaoh: return [UIColor(red: 1, green: 0.2, blue: 0.65, alpha: 1), UIColor(red: 0.15, green: 0.9, blue: 1, alpha: 1)]
        case .dinosaur: return [UIColor(red: 1, green: 0.45, blue: 0.05, alpha: 1), UIColor(red: 0.95, green: 0.15, blue: 0.85, alpha: 1)]
        case .space: return [UIColor(red: 0.2, green: 1, blue: 0.4, alpha: 1), UIColor(red: 1, green: 0.3, blue: 0.9, alpha: 1)]
        case .pets: return [UIColor(red: 1, green: 0.45, blue: 0.7, alpha: 1), UIColor(red: 0.3, green: 0.75, blue: 1, alpha: 1)]
        }
    }
    /// 台面图的亮度系数（hj 12-15：萌宠台太亮，白球看不清）
    var fieldBrightness: CGFloat {
        switch self {
        case .pets: return 0.5
        default: return 1
        }
    }
    /// 转盘的底色
    var discColor: UIColor {
        switch self {
        case .pharaoh: return UIColor(red: 0.12, green: 0.2, blue: 0.62, alpha: 1)
        case .dinosaur: return UIColor(red: 0.85, green: 0.35, blue: 0.05, alpha: 1)
        case .space: return UIColor(red: 0.45, green: 0.1, blue: 0.8, alpha: 1)
        case .pets: return UIColor(red: 0.8, green: 0.3, blue: 0.5, alpha: 1)
        }
    }
    /// 图没到时立体头的颜色和眼睛的光
    var headColor: UIColor {
        switch self {
        case .pharaoh: return UIColor(red: 1, green: 0.78, blue: 0.3, alpha: 1)
        case .dinosaur: return UIColor(red: 0.95, green: 0.45, blue: 0.1, alpha: 1)
        case .space: return UIColor(red: 0.35, green: 0.9, blue: 0.35, alpha: 1)
        case .pets: return UIColor(red: 1, green: 0.62, blue: 0.25, alpha: 1)
        }
    }
    var eyeGlow: UIColor {
        switch self {
        case .pharaoh: return .cyan
        case .dinosaur: return .yellow
        case .space: return UIColor(red: 0.3, green: 0.6, blue: 1, alpha: 1)
        case .pets: return UIColor(red: 0.4, green: 1, blue: 0.5, alpha: 1)
        }
    }
    /// 卡片的底色
    var cardColors: [Color] {
        switch self {
        case .pharaoh: return [Color(red: 0.08, green: 0.12, blue: 0.42), Color(red: 0.03, green: 0.05, blue: 0.2)]
        case .dinosaur: return [Color(red: 0.08, green: 0.32, blue: 0.12), Color(red: 0.02, green: 0.12, blue: 0.04)]
        case .space: return [Color(red: 0.2, green: 0.06, blue: 0.4), Color(red: 0.02, green: 0.01, blue: 0.1)]
        case .pets: return [Color(red: 1, green: 0.6, blue: 0.75), Color(red: 0.5, green: 0.25, blue: 0.5)]
        }
    }
    /// 存档分开：每张台的任务进度各算各的（法老台沿用原来的键，恐龙台沿用 12-15 第一版的键）
    var storeKey: String {
        switch self {
        case .pharaoh: return "rampTable.rules.v1"
        case .dinosaur: return "rampTable.rules.dino.v1"
        default: return "rampTable.rules.\(rawValue).v1"
        }
    }

    // 机关的名字（横幅上显示）
    func mouthBanner(_ p: Int) -> String {
        switch self {
        case .pharaoh: return String(localized: "PHARAOH'S MOUTH +\(p)")
        case .dinosaur: return String(localized: "T-REX BITE +\(p)")
        case .space: return String(localized: "ALIEN SNACK +\(p)")
        case .pets: return String(localized: "KITTY GULP +\(p)")
        }
    }
    func fountainBanner(_ p: Int) -> String {
        switch self {
        case .pharaoh: return String(localized: "FOUNTAIN +\(p)")
        case .dinosaur: return String(localized: "GEYSER +\(p)")
        case .space: return String(localized: "COMET +\(p)")
        case .pets: return String(localized: "BUBBLES +\(p)")
        }
    }
    func popBanner(_ p: Int) -> String {
        switch self {
        case .pharaoh: return String(localized: "PYRAMID +\(p)")
        case .dinosaur: return String(localized: "VOLCANO +\(p)")
        case .space: return String(localized: "LIFTOFF +\(p)")
        case .pets: return String(localized: "WOOF! +\(p)")
        }
    }

    /// 调试参数直接进某一台：-pinballTheme dinosaur
    static var launchTheme: PinballTheme? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-pinballTheme"), i + 1 < args.count else { return nil }
        return PinballTheme(rawValue: args[i + 1])
    }
}
