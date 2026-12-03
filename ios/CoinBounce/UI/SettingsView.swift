import SwiftUI

// MARK: - 设置页
struct SettingsView: View {
    @ObservedObject var settingsStore: SettingsStore = .shared
    @ObservedObject var ads: AdsManager = .shared
    @ObservedObject private var store = Store.shared
    @Environment(\.dismiss) private var dismiss

    private var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "-"
        let build = info?["CFBundleVersion"] as? String ?? "-"
        return "\(version) (\(build))"
    }

    var body: some View {
        NavigationView {
            Form {
                Section("Sound & Vibration") {
                    Toggle(isOn: $settingsStore.settings.soundEnabled) {
                        Label("Sound Effects", systemImage: "speaker.wave.2.fill")
                    }
                    Toggle(isOn: $settingsStore.settings.musicEnabled) {
                        Label("Music", systemImage: "music.note")
                    }
                    Toggle(isOn: $settingsStore.settings.hapticsEnabled) {
                        Label("Vibration", systemImage: "iphone.radiowaves.left.and.right")
                    }
                }

                // v14 内购：VIP（不看广告直接领 +50、每日奖励翻倍）和恢复购买
                Section("Shop") {
                    if store.isVIP {
                        Label("VIP is active", systemImage: "crown.fill")
                    } else {
                        Button {
                            Task { await store.buy(Store.vipID) }
                        } label: {
                            HStack {
                                Label("VIP: +50 without ads, double daily bonus", systemImage: "crown.fill")
                                Spacer()
                                Text(verbatim: store.price(Store.vipID) ?? "…").foregroundColor(.secondary)
                            }
                        }
                        .disabled(store.busy || store.price(Store.vipID) == nil)
                        .accessibilityIdentifier("buyVIP")
                    }
                    if store.sideGuardActive() {
                        Label {
                            Text(verbatim: String(localized: "Side Guard is on · \(SideGuardButton.clock(store.sideGuardRemaining())) left"))
                        } icon: { Image(systemName: "shield.lefthalf.filled") }
                    }
                    Button {
                        Task { await store.restore() }
                    } label: {
                        Label("Restore Purchases", systemImage: "arrow.clockwise")
                    }
                    .disabled(store.busy)
                    if let e = store.lastError {
                        Text(verbatim: e).font(.footnote).foregroundColor(.red)
                    }
                    Text("Coins are virtual and have no real-world value.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }

                Section("Help & Privacy") {
                    Link(destination: AppConfig.supportURL) {
                        Label("Support", systemImage: "questionmark.circle.fill")
                    }
                    Link(destination: AppConfig.privacyPolicyURL) {
                        Label("Privacy Policy", systemImage: "hand.raised.fill")
                    }
                    if ads.privacyOptionsRequired {
                        Button {
                            ads.presentPrivacyOptions()
                        } label: {
                            Label("Ad Privacy Options", systemImage: "slider.horizontal.3")
                        }
                    }
                }

                Section {
                    HStack {
                        Text("Version")
                        Spacer()
                        Text(versionText).foregroundColor(.secondary)
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .tint(Color(red: 0.85, green: 0.6, blue: 0.1))
    }
}

// MARK: - 设置按钮
struct SettingsButton: View {
    let action: () -> Void

    var body: some View {
        Button {
            AudioManager.shared.play(.buttonTap)
            action()
        } label: {
            Image(systemName: "gearshape.fill")
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(.white)
                .frame(width: 30, height: 30)
                .background(Circle().fill(Color.black.opacity(0.55)))
                .overlay(Circle().stroke(Color.arcadeGold.opacity(0.8), lineWidth: 1))
        }
        .accessibilityLabel("Settings")
    }
}
