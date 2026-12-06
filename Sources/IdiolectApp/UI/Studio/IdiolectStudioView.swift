import SwiftUI

struct IdiolectStudioView: View {
    @Bindable var coordinator: DictationCoordinator
    var onOpenOnboarding: () -> Void = {}
    @State private var selectedTab: StudioTab = .overview

    enum StudioTab: String, CaseIterable, Identifiable {
        case overview
        case personalization
        case inputSettings
        case modelSettings
        case privacySettings

        var id: String { rawValue }

        @MainActor
        func localizedTitle(using coordinator: DictationCoordinator) -> String {
            switch self {
            case .overview: return coordinator.t("홈", "Home", ja: "ホーム", zh: "首页")
            case .personalization: return coordinator.t("내 단어", "My Words", ja: "マイ単語", zh: "我的词库")
            case .inputSettings: return coordinator.t("단축키 · 입력", "Input & Keys", ja: "入力・ショートカット", zh: "输入与快捷键")
            case .modelSettings: return coordinator.t("음성 · 모델", "Speech & Models", ja: "音声・モデル", zh: "语音与模型")
            case .privacySettings: return coordinator.t("기록 · 고급", "Privacy & Updates", ja: "プライバシー・更新", zh: "隐私与更新")
            }
        }

        var symbol: String {
            switch self {
            case .overview: return "circle.grid.2x2"
            case .personalization: return "sparkles"
            case .inputSettings: return "keyboard"
            case .modelSettings: return "cpu"
            case .privacySettings: return "lock.shield"
            }
        }

        static let dashboardTabs: [StudioTab] = [.overview, .personalization]
        static let settingsTabs: [StudioTab] = [.inputSettings, .modelSettings, .privacySettings]
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 9) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 30, height: 30)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Idiolect")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(IdiolectTheme.textPrimary)
                        Text("1인용 로컬 음성 입력")
                            .font(.system(size: 10.5))
                            .foregroundStyle(IdiolectTheme.textMuted)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 34)
                .padding(.bottom, 12)

                sidebarSectionHeader("대시보드")
                ForEach(StudioTab.dashboardTabs) { tab in
                    sidebarRow(tab)
                }

                sidebarSectionHeader("설정")
                    .padding(.top, 10)
                ForEach(StudioTab.settingsTabs) { tab in
                    sidebarRow(tab)
                }

                Spacer()

                Spacer()
            }
            .padding(12)
            .frame(width: 216)
            .frame(maxHeight: .infinity)
            .background(IdiolectTheme.surfaceSidebar)

            Rectangle()
                .fill(IdiolectTheme.borderHairline)
                .frame(width: 1)

            Group {
                switch selectedTab {
                case .overview:
                    OverviewPlaygroundView(coordinator: coordinator)
                case .personalization:
                    PersonalizationView(coordinator: coordinator)
                case .inputSettings:
                    SettingsInputView(coordinator: coordinator)
                case .modelSettings:
                    SettingsModelsView(coordinator: coordinator)
                case .privacySettings:
                    SettingsPrivacyAdvancedView(
                        coordinator: coordinator,
                        onOpenOnboarding: onOpenOnboarding
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(IdiolectTheme.canvasBg)
        }
        .frame(minWidth: 820, minHeight: 540)
    }

    private func sidebarSectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(IdiolectTheme.textMuted)
            .padding(.horizontal, 10)
            .padding(.bottom, 2)
    }

    private func sidebarRow(_ tab: StudioTab) -> some View {
        Button {
            selectedTab = tab
        } label: {
            HStack(spacing: 9) {
                Image(systemName: tab.symbol)
                    .font(.system(size: 12.5))
                    .frame(width: 16)
                Text(tab.localizedTitle(using: coordinator))
                    .font(.system(size: 13, weight: selectedTab == tab ? .semibold : .regular))
                Spacer()
                if tab == .personalization && coordinator.hasAnyUnseenPersonalization {
                    Text("NEW")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(IdiolectTheme.primaryButtonFg)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(IdiolectTheme.statusEmerald))
                }
            }
            .foregroundStyle(selectedTab == tab ? IdiolectTheme.textPrimary : IdiolectTheme.textSecondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(selectedTab == tab ? IdiolectTheme.selectionFill : Color.clear)
            )
        }
        .buttonStyle(.plain)
    }
}
