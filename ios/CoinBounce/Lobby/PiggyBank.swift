import SwiftUI
import Combine

// MARK: - v14 存钱罐（hj 12-01 同意做，灵感来自市场调研里 Sled Surfers 的存钱罐；这里是免费版，不涉及内购）
/// 每花 1 枚金币（推币机投币、老虎机下注、轮盘、弹珠台…），存钱罐里存 1%，最多存 100 枚。
/// 存到 10 枚以上，每天可以在大厅砸开一次，里面的整枚金币全部到账（不足 1 枚的零头留着）。
/// 这是额外送的。比例定成 1% 的原因（hj 12-01：整体投币 / 出币比例要略低于 1）：推币机的设计返还率约 0.985
/// （BossPlan.analyticReturn；12-01 实测稳定后前沿出币 92–94%，和模型一致），加上这 1% 是 0.995 左右，仍然低于 1。
/// 一开始定的 5% 会把它抬到 1 以上
final class PiggyBank: ObservableObject {
    static let shared = PiggyBank()
    /// 每花 1 枚存多少「分」（100 分 = 1 枚）
    static let centsPerCoin = 1
    static let capCoins = 100
    static let minBreakCoins = 10

    private let defaults: UserDefaults
    private let keyCents: String, keyDay: String
    private let credit: (Int) -> Void
    @Published private(set) var cents: Int
    @Published private(set) var lastBreakDay: String?

    init(defaults: UserDefaults = .standard, key: String = "CoinBounce.PiggyBank",
         credit: @escaping (Int) -> Void = { n in GameState.shared.addCoins(n, source: .other); GameState.shared.saveNow() }) {
        self.defaults = defaults
        keyCents = key + ".cents"
        keyDay = key + ".day"
        self.credit = credit
        cents = max(0, defaults.integer(forKey: keyCents))
        lastBreakDay = defaults.string(forKey: keyDay)
    }

    /// 罐子里现在有几枚整的
    var coins: Int { cents / 100 }
    var isFull: Bool { cents >= PiggyBank.capCoins * 100 }

    /// 花了 spent 枚金币：按比例存进去，存满为止
    func add(spent: Int) {
        guard spent > 0, !isFull else { return }
        cents = min(PiggyBank.capCoins * 100, cents + spent * PiggyBank.centsPerCoin)
        defaults.set(cents, forKey: keyCents)
    }

    func brokenToday(now: Date = Date()) -> Bool { lastBreakDay == DailyBonus.dayKey(now) }
    func canBreak(now: Date = Date()) -> Bool { coins >= PiggyBank.minBreakCoins && !brokenToday(now: now) }

    /// 测试用：直接把罐子设成多少分
    func cents_forTesting(_ c: Int) { cents = c; defaults.set(c, forKey: keyCents) }

    /// 付费砸罐最少给多少枚（罐里没几枚的时候买，也值这个价）
    static let paidMinimum = 300
    /// 付费砸罐现在能给多少枚：罐里整枚的两倍，最少 paidMinimum
    var paidPayout: Int { max(PiggyBank.paidMinimum, coins * 2) }
    /// 付费砸罐（内购买成以后调）：不看今天免费砸过没有，也不占免费的那一次。返回到账几枚
    @discardableResult
    func paidBreak() -> Int {
        let n = paidPayout
        cents -= coins * 100
        defaults.set(cents, forKey: keyCents)
        credit(n)
        return n
    }

    /// 砸开：返回到账几枚（0 = 现在不能砸）
    @discardableResult
    func breakOpen(now: Date = Date()) -> Int {
        guard canBreak(now: now) else { return 0 }
        let n = coins
        cents -= n * 100
        lastBreakDay = DailyBonus.dayKey(now)
        defaults.set(cents, forKey: keyCents)
        defaults.set(lastBreakDay, forKey: keyDay)
        credit(n)
        return n
    }
}

/// 大厅里的存钱罐：能砸时晃动、显示「砸开 +N」，不能砸时显示存了多少
struct PiggyBankButton: View {
    @ObservedObject var bank = PiggyBank.shared
    /// 砸开了（到账几枚）
    var onBreak: (Int) -> Void = { _ in }
    /// 还不能砸的时候点了一下（让兔女郎解释规则）
    var onPeek: () -> Void = {}
    @State private var wiggle = false
    @State private var burst: Int?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { tl in
            let ready = bank.canBreak(now: tl.date)
            Button {
                let n = bank.breakOpen()
                guard n > 0 else { onPeek(); return }
                AudioManager.shared.play(.winBig)
                AudioManager.shared.play(.coinDrop)
                HapticManager.shared.jackpot()
                burst = n
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { burst = nil }
                onBreak(n)
            } label: {
                VStack(spacing: 3) {
                    ZStack {
                        if ready {
                            Circle().fill(RadialGradient(colors: [ArtPalette.gold.opacity(0.7), .clear], center: .center, startRadius: 2, endRadius: 44))
                                .frame(width: 88, height: 88)
                        }
                        PiggyArt(fill: CGFloat(bank.cents) / CGFloat(PiggyBank.capCoins * 100))
                            .frame(width: 62, height: 52)
                            .saturation(ready ? 1 : 0.7)
                            .rotationEffect(.degrees(ready && wiggle ? 6 : (ready ? -6 : 0)))
                        if let burst {
                            Text(verbatim: "+\(burst)")
                                .font(.system(size: 26, weight: .black, design: .rounded))
                                .foregroundColor(ArtPalette.goldLight)
                                .shadow(color: ArtPalette.outline, radius: 0, x: 1.5, y: 1.5)
                                .offset(y: -48)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                    .frame(width: 70, height: 64)
                    Group {
                        if ready {
                            Text("BREAK +\(bank.coins)")
                        } else {
                            Text(verbatim: "\(bank.coins)/\(PiggyBank.capCoins)")
                        }
                    }
                    .font(.system(size: 13, weight: .black, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(ready ? Color(red: 0.35, green: 0.12, blue: 0) : .white.opacity(0.85))
                    .padding(.horizontal, 9).padding(.vertical, 3)
                    .background(Group {
                        if ready { GoldGloss(shape: Capsule()) } else { Capsule().fill(Color.black.opacity(0.6)) }
                    })
                    .overlay(Capsule().stroke(ArtPalette.gold.opacity(0.8), lineWidth: 1))
                }
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityIdentifier("piggyBank")
            .accessibilityLabel(Text("Piggy bank"))
            .accessibilityValue(Text(verbatim: "\(bank.coins)"))
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.6), value: burst)
        .onAppear { withAnimation(.easeInOut(duration: 0.5).repeatForever(autoreverses: true)) { wiggle = true } }
    }
}

/// 存钱罐的画（代码画的，先顶着；以后可以换成图）：粉色小猪，背上一道投币口，肚子里的金色随存量升高
struct PiggyArt: View {
    /// 0…1：存了多少
    var fill: CGFloat
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let pink = Color(red: 1.0, green: 0.6, blue: 0.72), deep = Color(red: 0.85, green: 0.35, blue: 0.5)
            ZStack {
                // 腿
                ForEach([0.3, 0.68], id: \.self) { x in
                    RoundedRectangle(cornerRadius: 3).fill(deep).frame(width: w * 0.12, height: h * 0.2).position(x: w * x, y: h * 0.9)
                }
                // 耳朵
                Triangle().fill(deep).frame(width: w * 0.16, height: h * 0.2).rotationEffect(.degrees(-18)).position(x: w * 0.3, y: h * 0.2)
                // 身体：肚子里的金色从下往上涨
                Ellipse()
                    .fill(LinearGradient(colors: [Color.white.opacity(0.9), pink, deep], startPoint: .top, endPoint: .bottom))
                    .overlay(
                        Rectangle()
                            .fill(LinearGradient(colors: [ArtPalette.goldLight, ArtPalette.gold], startPoint: .top, endPoint: .bottom))
                            .frame(height: h * 0.66 * max(0, min(1, fill)))
                            .frame(maxHeight: .infinity, alignment: .bottom)
                            .opacity(0.75)
                            .mask(Ellipse())
                    )
                    .overlay(Ellipse().stroke(ArtPalette.outline, lineWidth: 1.5))
                    .frame(width: w * 0.8, height: h * 0.66)
                    .position(x: w * 0.47, y: h * 0.55)
                // 投币口
                Capsule().fill(ArtPalette.outline).frame(width: w * 0.24, height: h * 0.06).position(x: w * 0.45, y: h * 0.29)
                // 鼻子
                Ellipse().fill(deep).overlay(Ellipse().stroke(ArtPalette.outline, lineWidth: 1.2)).frame(width: w * 0.2, height: h * 0.3).position(x: w * 0.88, y: h * 0.56)
                Circle().fill(ArtPalette.outline).frame(width: w * 0.035).position(x: w * 0.86, y: h * 0.56)
                Circle().fill(ArtPalette.outline).frame(width: w * 0.035).position(x: w * 0.91, y: h * 0.56)
                // 眼睛
                Circle().fill(ArtPalette.outline).frame(width: w * 0.06).position(x: w * 0.68, y: h * 0.42)
            }
        }
    }
}

private struct Triangle: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.midX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}
