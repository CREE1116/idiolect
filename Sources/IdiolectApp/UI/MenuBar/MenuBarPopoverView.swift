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
                            ? "\(coordinator.hotkeyBinding.shortHint) 누르고 말하기"
                            : "손쉬운 사용 권한 필요"
                    )
                    .font(.system(size: 11))
                    .foregroundStyle(IdiolectTheme.textSecondary)
                }

                Spacer()

                IdiolectPrimaryButton(title: "열기") {
                    AppWindowManager.shared.showStudio(coordinator: coordinator)
                }
            }

            Divider().overlay(IdiolectTheme.borderHairline)

            HStack {
                Text("엔진")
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
                    IdiolectSecondaryButton(title: "손쉬운 사용 권한 켜기", systemImage: "cursorarrow.click.2") {
                        coordinator.openAccessibilitySettings()
                    }
                }
            }

            Divider().overlay(IdiolectTheme.borderHairline)

            HStack {
                IdiolectGhostButton(title: "초기 설정") {
                    AppWindowManager.shared.showOnboarding(coordinator: coordinator)
                }
                Spacer()
                IdiolectGhostButton(title: "종료") {
                    NSApp.terminate(nil)
                }
            }
        }
        .padding(14)
        .frame(width: 270)
        .background(IdiolectTheme.canvasBg)
    }
}
