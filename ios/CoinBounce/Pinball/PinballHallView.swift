import SwiftUI

// MARK: - 1.3 弹珠台厅：进门先选台（法老、恐龙、太空、萌宠），和老虎机厅一样
struct PinballHallView: View {
    let onExit: () -> Void
    @ObservedObject private var gameState = GameState.shared
    @State private var selected: PinballTheme? = PinballHallView.initialTheme
    @State private var showSettings = false

    /// 调试参数直接进某一台：-pinballTheme dinosaur；老的 -pinballDemo 不带主题时进法老台；-startPinball 停在选台画面
    static var initialTheme: PinballTheme? {
        if let t = PinballTheme.launchTheme { return t }
        let args = ProcessInfo.processInfo.arguments
        return args.contains("-pinballDemo") ? .pharaoh : nil
    }

    /// 调试参数 -pinballAll：没图的台也列出来
    static let showAll = ProcessInfo.processInfo.arguments.contains("-pinballAll")

    var body: some View {
        ZStack {
            if let theme = selected {
                RampTableView(theme: theme, onExit: { withAnimation(.easeInOut(duration: 0.25)) { selected = nil } })
                    .id(theme)
                    .transition(.opacity)
            } else {
                picker.transition(.opacity)
            }
        }
        .onChange(of: selected) { t in PinballMusic.play(t) }
        .onAppear { PinballMusic.play(selected) }
        .onDisappear { PinballMusic.play(nil) }
    }

    private var picker: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let n = CGFloat(max(1, PinballTheme.allCases.filter { $0.hasArt || PinballHallView.showAll }.count))
            let cardH = min(230, (h - 100) / n - 12)
            ZStack {
                LinearGradient(colors: [Color(red: 0.04, green: 0.06, blue: 0.2), Color(red: 0.02, green: 0.02, blue: 0.08)], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
                RadialGradient(colors: [ArtPalette.gold.opacity(0.2), .clear], center: UnitPoint(x: 0.5, y: 0.1), startRadius: 0, endRadius: 420)
                    .ignoresSafeArea()
                GoldSparks().ignoresSafeArea().allowsHitTesting(false)
                VStack(spacing: 12) {
                    HStack(spacing: 8) {
                        LobbyBackButton { onExit() }
                        CoinBalanceView(coins: gameState.availableCoins, height: 30, width: 130)
                        Spacer(minLength: 0)
                        SettingsButton { showSettings = true }
                    }
                    .frame(height: 36)
                    .padding(.horizontal, 10).padding(.top, 4)
                    Text("Choose a table")
                        .font(.system(size: 22, weight: .black, design: .rounded))
                        .foregroundStyle(LinearGradient(colors: [.white, ArtPalette.goldLight, ArtPalette.gold], startPoint: .top, endPoint: .bottom))
                        .shadow(color: .black.opacity(0.6), radius: 0, x: 1.5, y: 1.5)
                    ForEach(PinballTheme.allCases.filter { $0.hasArt || PinballHallView.showAll }) { theme in
                        Button {
                            AudioManager.shared.play(.buttonTap)
                            HapticManager.shared.slotStart()
                            withAnimation(.easeInOut(duration: 0.25)) { selected = theme }
                        } label: {
                            PinballTableCard(theme: theme, width: w - 24, height: cardH)
                        }
                        .buttonStyle(PressScaleStyle())
                        .accessibilityIdentifier("pinballTable_\(theme.rawValue)")
                        .accessibilityLabel(Text(verbatim: theme.title))
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .overlay(FilmOverlay())
        .sheet(isPresented: $showSettings) { SettingsView() }
    }
}

/// 一张台的招牌：背板图铺满，底下一条渐暗，上面是名字、一句介绍和「开玩」
struct PinballTableCard: View {
    let theme: PinballTheme
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            RoundedRectangle(cornerRadius: 22).fill(LinearGradient(colors: theme.cardColors, startPoint: .top, endPoint: .bottom))
            if let img = UIImage(named: theme.backdropImage) {
                Image(uiImage: img).resizable().scaledToFill().frame(width: width, height: height).clipped()
            }
            LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .center, endPoint: .bottom)
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: theme.title)
                        .font(.system(size: height * 0.14, weight: .black, design: .serif))
                        .foregroundStyle(LinearGradient(colors: [.white, ArtPalette.goldLight, ArtPalette.gold], startPoint: .top, endPoint: .bottom))
                        .shadow(color: .black.opacity(0.8), radius: 0, x: 2, y: 2)
                        .lineLimit(1).minimumScaleFactor(0.5)
                    Text(verbatim: theme.tagline)
                        .font(.system(size: height * 0.07, weight: .bold, design: .rounded))
                        .foregroundColor(.white.opacity(0.9))
                        .lineLimit(1).minimumScaleFactor(0.6)
                }
                Spacer(minLength: 6)
                Text("PLAY")
                    .font(.system(size: height * 0.09, weight: .black, design: .rounded))
                    .foregroundColor(Color(red: 0.4, green: 0.12, blue: 0))
                    .padding(.horizontal, height * 0.12).padding(.vertical, height * 0.035)
                    .background(GoldGloss(shape: Capsule()))
                    .overlay(Capsule().stroke(Color.white.opacity(0.7), lineWidth: 1))
            }
            .padding(14)
            RoundedRectangle(cornerRadius: 22)
                .stroke(LinearGradient(colors: [ArtPalette.goldLight, ArtPalette.gold, ArtPalette.goldDeep], startPoint: .top, endPoint: .bottom), lineWidth: 4)
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .shadow(color: .black.opacity(0.55), radius: 8, y: 5)
    }
}

/// 台子自己的背景音乐：恐龙台换成丛林鼓点那首，离开台子换回大厅音乐
enum PinballMusic {
    static func play(_ theme: PinballTheme?) {
        AudioManager.shared.setMusicTrack(theme?.musicFile)
    }
}
