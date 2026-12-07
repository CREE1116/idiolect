import SwiftUI

struct MenuBarPopoverView: View {
    @Bindable var coordinator: DictationCoordinator

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 20, height: 20)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .frame(width: 28, height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(IdiolectTheme.surfaceElevated)
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .strokeBorder(IdiolectTheme.borderHairline, lineWidth: 1)
                            )
                    )

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("Idiolect")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(IdiolectTheme.textPrimary)
                        IdiolectStatusDot(tone: coordinator.eventTapActive ? .active : .warning)
                    }
                    Text(
                        coordinator.eventTapActive
                            ? coordinator.t(
                                "\(coordinator.hotkeyBinding.shortHint) 누르고 말하기",
                                "Hold \(coordinator.hotkeyBinding.shortHint) to speak",
                                ja: "\(coordinator.hotkeyBinding.shortHint) を押して話す",
                                zh: "按住 \(coordinator.hotkeyBinding.shortHint) 说话"
                            )
                            : coordinator.t(
                                "손쉬운 사용 권한 필요",
                                "Accessibility required",
                                ja: "アクセシビリティ権限が必要",
                                zh: "需要辅助功能权限"
                            )
                    )
                    .font(.system(size: 11))
                    .foregroundStyle(IdiolectTheme.textSecondary)
                }

                Spacer()

                IdiolectPrimaryButton(title: coordinator.t("열기", "Open", ja: "開く", zh: "打开")) {
                    AppWindowManager.shared.showStudio(coordinator: coordinator)
                }
            }

            Divider().overlay(IdiolectTheme.borderHairline)

            HStack {
                Text(coordinator.t("엔진", "Engine", ja: "エンジン", zh: "引擎"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(IdiolectTheme.textMuted)
                Spacer()
                Text(coordinator.speechEngineKind.shortBadge)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(IdiolectTheme.textPrimary)
            }

            if !coordinator.eventTapActive {
                VStack(alignment: .leading, spacing: 6) {
                    Text(coordinator.hotkeyTransportLabel)
                        .font(.system(size: 10.5))
                        .foregroundStyle(IdiolectTheme.textMuted)
                    IdiolectSecondaryButton(
                        title: coordinator.t("손쉬운 사용 권한 켜기", "Enable Accessibility", ja: "アクセシビリティを有効化", zh: "开启辅助功能权限"),
                        systemImage: "cursorarrow.click.2"
                    ) {
                        coordinator.openAccessibilitySettings()
                    }
                }
            }

            Divider().overlay(IdiolectTheme.borderHairline)

            HStack {
                IdiolectGhostButton(title: coordinator.t("초기 설정", "Setup", ja: "初期設定", zh: "初始设置")) {
                    AppWindowManager.shared.showOnboarding(coordinator: coordinator)
                }
                Spacer()
                IdiolectGhostButton(title: coordinator.t("종료", "Quit", ja: "終了", zh: "退出")) {
                    NSApp.terminate(nil)
                }
            }
        }
        .padding(14)
        .frame(width: 270)
        .background(IdiolectTheme.canvasBg)
    }
}
