import SwiftUI
import UIKit

// MARK: - 1.3 弹珠台主题（hj 12-15：像老虎机一样多主题，先做恐龙）
/// 同一张台子的布局和物理，换图、换中央机关造型、换吞球的头、换喷泉颜色和音乐
enum PinballTheme: String, CaseIterable, Identifiable, Codable {
    case pharaoh, dinosaur
    var id: String { rawValue }

    var title: String {
        switch self {
        case .pharaoh: return String(localized: "PHARAOH PINBALL")
        case .dinosaur: return String(localized: "DINO PINBALL")
        }
    }

    var tagline: String {
        switch self {
        case .pharaoh: return String(localized: "Pyramids, the vortex and the golden mask")
        case .dinosaur: return String(localized: "Volcano, geysers and a hungry T-rex")
        }
    }

    /// 台面、背板、坡道面的图
    var fieldImage: String { self == .pharaoh ? "PinballPharaohField" : "PinballDinoField" }
    var backdropImage: String { self == .pharaoh ? "PinballPharaohBackdrop" : "PinballDinoBackdrop" }
    var rampImage: String { self == .pharaoh ? "PinballPharaohRamp" : "PinballDinoRamp" }
    /// 吞球的头：闭嘴 / 张嘴两张透明图（图没到时用立体造型代替）
    var mouthClosedImage: String { self == .pharaoh ? "PinballPharaohMouthClosed" : "PinballDinoMouthClosed" }
    var mouthOpenImage: String { self == .pharaoh ? "PinballPharaohMouthOpen" : "PinballDinoMouthOpen" }
    /// 背景音乐（nil = 用大厅那首）
    var musicFile: String? { self == .pharaoh ? nil : "bgm_dino" }

    /// 喷泉 / 间歇泉的水色
    var fountainColor: UIColor {
        self == .pharaoh ? UIColor(red: 0.2, green: 0.95, blue: 1, alpha: 1) : UIColor(red: 0.55, green: 1, blue: 0.75, alpha: 1)
    }
    /// 两个喷泉底座的颜色（对比要强，hj：立靶不明显）
    var fountainPadColors: [UIColor] {
        switch self {
        case .pharaoh: return [UIColor(red: 1, green: 0.2, blue: 0.65, alpha: 1), UIColor(red: 0.15, green: 0.9, blue: 1, alpha: 1)]
        case .dinosaur: return [UIColor(red: 1, green: 0.45, blue: 0.05, alpha: 1), UIColor(red: 0.95, green: 0.15, blue: 0.85, alpha: 1)]
        }
    }
    /// 转盘的底色
    var discColor: UIColor {
        self == .pharaoh ? UIColor(red: 0.12, green: 0.2, blue: 0.62, alpha: 1) : UIColor(red: 0.85, green: 0.35, blue: 0.05, alpha: 1)
    }
    /// 卡片的底色和光
    var cardColors: [Color] {
        switch self {
        case .pharaoh: return [Color(red: 0.08, green: 0.12, blue: 0.42), Color(red: 0.03, green: 0.05, blue: 0.2)]
        case .dinosaur: return [Color(red: 0.08, green: 0.32, blue: 0.12), Color(red: 0.02, green: 0.12, blue: 0.04)]
        }
    }
    /// 存档分开：两张台的任务进度各算各的
    var storeKey: String { self == .pharaoh ? "rampTable.rules.v1" : "rampTable.rules.dino.v1" }

    /// 调试参数直接进某一台：-pinballTheme dinosaur
    static var launchTheme: PinballTheme? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-pinballTheme"), i + 1 < args.count else { return nil }
        return PinballTheme(rawValue: args[i + 1])
    }
}
