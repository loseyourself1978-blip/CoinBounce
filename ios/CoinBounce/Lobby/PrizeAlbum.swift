import SwiftUI

// MARK: - v15 奖品图鉴（12-05）：在四个游戏里做到某件事，就得到一张人物卡。12 张集齐有大奖。
// 为什么做：给玩家一个「还差几张」的长期目标，并且把人引到每一个游戏里去试（推币机 → 老虎机 → 轮盘 → 弹珠台）。
// 发的金币都是一次性的（每张 +20、集齐 +300），不改变长期的出币比例。

/// 图鉴里的一张卡
enum AlbumCard: String, CaseIterable, Identifiable {
    case caishen, ingot, wukong, staff, athena, shield, king, queen, boss, pharaoh, bunny, festival
    var id: String { rawValue }

    /// 卡面用哪张图（都是 hj 提供的人物图）
    var image: String {
        switch self {
        case .caishen: return "CaishenCheer"
        case .ingot: return "CaishenIngot"
        case .wukong: return "WukongCheer"
        case .staff: return "WukongStaff"
        case .athena: return "AthenaCheer"
        case .shield: return "AthenaShield"
        case .king: return "KingVictory"
        case .queen: return "KingQueenKiss"
        case .boss: return "BossKO"
        case .pharaoh: return "PinballPharaohBackdrop"
        case .bunny: return "BunnyBlowKiss"
        case .festival: return "XmasBunnyCheer"
        }
    }

    var title: String {
        switch self {
        case .caishen: return String(localized: "Fortune God")
        case .ingot: return String(localized: "Golden Ingot")
        case .wukong: return String(localized: "Monkey King")
        case .staff: return String(localized: "Golden Staff")
        case .athena: return String(localized: "Athena")
        case .shield: return String(localized: "Aegis Shield")
        case .king: return String(localized: "The King")
        case .queen: return String(localized: "Royal Kiss")
        case .boss: return String(localized: "Boss Down")
        case .pharaoh: return String(localized: "Pharaoh")
        case .bunny: return String(localized: "Lucky Bunny")
        case .festival: return String(localized: "Santa Bunny")
        }
    }

    /// 怎么拿到（没拿到的时候写在卡下面）
    var hint: String {
        switch self {
        case .caishen: return String(localized: "Big win on Fortune God")
        case .ingot: return String(localized: "Mega win on Fortune God")
        case .wukong: return String(localized: "Big win on Monkey King")
        case .staff: return String(localized: "Mega win on Monkey King")
        case .athena: return String(localized: "Big win on Athena's Temple")
        case .shield: return String(localized: "Mega win on Athena's Temple")
        case .king: return String(localized: "Defeat the boss")
        case .queen: return String(localized: "Hit the pusher JACKPOT")
        case .boss: return String(localized: "Defeat the boss 5 times")
        case .pharaoh: return String(localized: "Pinball jackpot")
        case .bunny: return String(localized: "Win a single number at roulette")
        case .festival: return String(localized: "Visit during Christmas")
        }
    }

    /// 卡面是不是铺满裁切（细长全身图、横图）
    var fillsFace: Bool { self == .pharaoh || self == .bunny || self == .festival }

    /// 限定卡（只有节日期间能拿）
    var limited: Bool { self == .festival }

    /// 老虎机中了大奖给哪张：tier 是庆祝的档次（0 普通大奖，1 以上是更大的）
    static func slots(theme: SlotTheme, tier: Int) -> [AlbumCard] {
        let pair: (AlbumCard, AlbumCard)
        switch theme {
        case .caishen: pair = (.caishen, .ingot)
        case .wukong: pair = (.wukong, .staff)
        case .athena: pair = (.athena, .shield)
        }
        return tier >= 1 ? [pair.0, pair.1] : [pair.0]
    }
}

final class PrizeAlbum: ObservableObject {
    /// 测试、自动玩的时候，全局这一份什么都不做（不往玩家的存档里发卡、发币）
    static let shared = PrizeAlbum(enabled: NSClassFromString("XCTestCase") == nil
                                   && !ProcessInfo.processInfo.arguments.contains(where: { ["-autoplay", "-autoplayLite", "-slotsDemo", "-pinballDemo"].contains($0) }))
    static let coinsPerCard = 20
    static let completeBonus = 300
    static let bossGoal = 5

    private let defaults: UserDefaults
    private let keyOwned: String, keySeen: String, keyDone: String
    private let credit: (Int) -> Void
    private let enabled: Bool
    @Published private(set) var owned: Set<AlbumCard>
    /// 拿到了但还没打开图鉴看过的（大厅按钮上的红点）
    @Published private(set) var unseen: Set<AlbumCard>
    @Published private(set) var completeBonusPaid: Bool
    /// 刚拿到的卡：屏幕顶上弹一下提示（界面显示完自己清掉）
    @Published var justCollected: AlbumCard?

    init(enabled: Bool = true, defaults: UserDefaults = .standard, key: String = "CoinBounce.PrizeAlbum",
         credit: @escaping (Int) -> Void = { n in GameState.shared.addCoins(n, source: .other); GameState.shared.saveNow() }) {
        self.defaults = defaults
        keyOwned = key + ".owned"; keySeen = key + ".unseen"; keyDone = key + ".complete"
        self.credit = credit
        self.enabled = enabled
        owned = Set((defaults.stringArray(forKey: keyOwned) ?? []).compactMap(AlbumCard.init(rawValue:)))
        unseen = Set((defaults.stringArray(forKey: keySeen) ?? []).compactMap(AlbumCard.init(rawValue:)))
        completeBonusPaid = defaults.bool(forKey: keyDone)
    }

    var isComplete: Bool { owned.count == AlbumCard.allCases.count }

    /// 拿到一张卡。已经有了就什么都不做。返回这次到账几枚金币（0 = 早就有了）
    @discardableResult
    func collect(_ card: AlbumCard) -> Int {
        guard enabled, !owned.contains(card) else { return 0 }
        owned.insert(card); unseen.insert(card)
        var pay = Self.coinsPerCard
        if isComplete, !completeBonusPaid { completeBonusPaid = true; pay += Self.completeBonus }
        save()
        credit(pay)
        justCollected = card
        return pay
    }

    func collect(_ cards: [AlbumCard]) { cards.forEach { collect($0) } }

    /// 打倒 BOSS：第一次给国王卡，满 5 次给 BOSS 卡
    func bossDefeated(total: Int) {
        collect(.king)
        if total >= Self.bossGoal { collect(.boss) }
    }

    /// 节日期间进大厅：给限定卡
    func visit(festival: Festival) {
        if festival == .christmas { collect(.festival) }
    }

    /// 打开图鉴看过了：红点清掉
    func markSeen() {
        guard !unseen.isEmpty else { return }
        unseen = []
        save()
    }

    private func save() {
        defaults.set(owned.map(\.rawValue).sorted(), forKey: keyOwned)
        defaults.set(unseen.map(\.rawValue).sorted(), forKey: keySeen)
        defaults.set(completeBonusPaid, forKey: keyDone)
    }
}

// MARK: - 卡面

struct AlbumCardFace: View {
    let card: AlbumCard
    let owned: Bool
    var body: some View {
        GeometryReader { geo in
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(LinearGradient(colors: owned ? [Color(red: 0.55, green: 0.1, blue: 0.2), Color(red: 0.18, green: 0.02, blue: 0.1)]
                                                       : [Color(white: 0.2), Color(white: 0.08)], startPoint: .top, endPoint: .bottom))
                if owned {
                    Circle().fill(RadialGradient(colors: [ArtPalette.gold.opacity(0.55), .clear], center: .center, startRadius: 2, endRadius: geo.size.width * 0.7))
                }
                // 细长的全身图（兔女郎）和横图（法老）铺满卡面、从头顶往下裁；其余人物图整张放进去
                Image(card.image)
                    .resizable()
                    .aspectRatio(contentMode: card.fillsFace ? .fill : .fit)
                    .frame(width: geo.size.width, height: geo.size.height * (card.fillsFace ? 1 : 1.25), alignment: .top)
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                    .clipped()
                    .saturation(owned ? 1 : 0)
                    .brightness(owned ? 0 : -0.75)
                    .opacity(owned ? 1 : 0.55)
                if !owned {
                    Image(systemName: "lock.fill")
                        .font(.system(size: geo.size.width * 0.26, weight: .bold))
                        .foregroundColor(.white.opacity(0.75))
                }
                if card.limited {
                    VStack {
                        HStack {
                            Spacer()
                            Text("LIMITED")
                                .font(.system(size: 9, weight: .black, design: .rounded))
                                .foregroundColor(.white)
                                .padding(.horizontal, 5).padding(.vertical, 2)
                                .background(Capsule().fill(Color.red))
                        }
                        Spacer()
                    }
                    .padding(5)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(owned ? ArtPalette.gold : Color.white.opacity(0.25), lineWidth: owned ? 2.5 : 1))
        }
        .aspectRatio(0.72, contentMode: .fit)
    }
}

// MARK: - 图鉴页面

struct PrizeAlbumSheet: View {
    @ObservedObject var album = PrizeAlbum.shared
    var onClose: () -> Void
    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        ZStack {
            Color.black.opacity(0.72).ignoresSafeArea().onTapGesture { onClose() }
            VStack(spacing: 10) {
                HStack {
                    Text("PRIZE ALBUM")
                        .font(.system(size: 24, weight: .black, design: .rounded))
                        .foregroundColor(ArtPalette.goldLight)
                    Spacer()
                    Text(verbatim: "\(album.owned.count)/\(AlbumCard.allCases.count)")
                        .font(.system(size: 18, weight: .heavy, design: .rounded)).monospacedDigit()
                        .foregroundColor(.white)
                    Button { AudioManager.shared.play(.buttonTap); onClose() } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 26)).foregroundColor(.white.opacity(0.85))
                    }
                    .accessibilityIdentifier("albumClose")
                    .accessibilityLabel(Text("Close"))
                }
                Text(verbatim: album.isComplete ? String(localized: "Album complete! You are a true Coin Warrior.")
                     : String(localized: "Each new card: +\(PrizeAlbum.coinsPerCard) coins. Collect all 12: +\(PrizeAlbum.completeBonus) coins."))
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundColor(.white.opacity(0.85))
                    .frame(maxWidth: .infinity, alignment: .leading)
                ScrollView(showsIndicators: false) {
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(AlbumCard.allCases) { card in
                            let has = album.owned.contains(card)
                            VStack(spacing: 4) {
                                AlbumCardFace(card: card, owned: has)
                                Text(verbatim: has ? card.title : card.hint)
                                    .font(.system(size: 11, weight: has ? .heavy : .medium, design: .rounded))
                                    .foregroundColor(has ? ArtPalette.goldLight : .white.opacity(0.7))
                                    .multilineTextAlignment(.center)
                                    .lineLimit(2).minimumScaleFactor(0.75)
                                    .frame(height: 28, alignment: .top)
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(Text(verbatim: has ? card.title : card.hint))
                        }
                    }
                }
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 22).fill(LinearGradient(colors: [Color(red: 0.3, green: 0.05, blue: 0.14), Color(red: 0.1, green: 0.01, blue: 0.06)], startPoint: .top, endPoint: .bottom)))
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(ArtPalette.gold, lineWidth: 2))
            .padding(.horizontal, 16).padding(.vertical, 60)
        }
        .onAppear { album.markSeen() }
        .accessibilityIdentifier("prizeAlbum")
    }
}

// MARK: - 大厅按钮

struct PrizeAlbumButton: View {
    @ObservedObject var album = PrizeAlbum.shared
    var onOpen: () -> Void
    var body: some View {
        Button { AudioManager.shared.play(.buttonTap); onOpen() } label: {
            Image(systemName: "rectangle.stack.fill")
                .font(.system(size: 14, weight: .black))
                .foregroundColor(ArtPalette.goldLight)
                .frame(width: 32, height: 32)
                .background(Circle().fill(Color.black.opacity(0.6)))
                .overlay(Circle().stroke(ArtPalette.gold.opacity(0.85), lineWidth: 1.5))
                .overlay(alignment: .topTrailing) {
                    // 有没看过的新卡：红点里写几张
                    if !album.unseen.isEmpty {
                        Text(verbatim: "\(album.unseen.count)")
                            .font(.system(size: 10, weight: .black, design: .rounded))
                            .foregroundColor(.white)
                            .frame(width: 16, height: 16)
                            .background(Circle().fill(Color.red))
                            .offset(x: 5, y: -5)
                    }
                }
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityIdentifier("prizeAlbumButton")
        .accessibilityLabel(Text("Prize album"))
    }
}

// MARK: - 拿到新卡的提示（盖在所有画面上面，不挡触摸）

struct AlbumToast: View {
    @ObservedObject var album = PrizeAlbum.shared
    @State private var shown: AlbumCard?
    var body: some View {
        VStack {
            if let card = shown {
                HStack(spacing: 10) {
                    AlbumCardFace(card: card, owned: true).frame(width: 46)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("NEW CARD")
                            .font(.system(size: 12, weight: .black, design: .rounded))
                            .foregroundColor(ArtPalette.goldLight)
                        Text(verbatim: card.title)
                            .font(.system(size: 17, weight: .black, design: .rounded))
                            .foregroundColor(.white)
                    }
                    Text(verbatim: "+\(PrizeAlbum.coinsPerCard)")
                        .font(.system(size: 18, weight: .black, design: .rounded))
                        .foregroundColor(ArtPalette.goldLight)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(Capsule().fill(Color.black.opacity(0.82)))
                .overlay(Capsule().stroke(ArtPalette.gold, lineWidth: 1.5))
                .transition(.move(edge: .top).combined(with: .opacity))
                .padding(.top, 96)
            }
            Spacer()
        }
        .allowsHitTesting(false)
        .onChange(of: album.justCollected) { card in
            guard let card else { return }
            withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) { shown = card }
            AudioManager.shared.play(.winBig)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) {
                withAnimation(.easeIn(duration: 0.3)) { if shown == card { shown = nil } }
                if album.justCollected == card { album.justCollected = nil }
            }
        }
    }
}
