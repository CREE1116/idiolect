import SwiftUI

struct SettingsInputView: View {
    @Bindable var coordinator: DictationCoordinator

    private enum GraceOption: Int, CaseIterable, Identifiable {
        case fast = 50
        case standard = 75
        case relaxed = 120

        var id: Int { rawValue }
        var label: String {
            switch self {
            case .fast: return "50ms 빠름"
            case .standard: return "75ms 기본"
            case .relaxed: return "120ms 여유"
            }
        }
    }

    private enum ClipboardDelayOption: Int, CaseIterable, Identifiable {
        case quick = 300
        case standard = 450
        case safe = 650

        var id: Int { rawValue }
        var label: String {
            switch self {
            case .quick: return "300ms"
            case .standard: return "450ms 기본"
            case .safe: return "650ms 안전"
            }
        }
    }

    private let quickPresets: [HotkeyBinding] = [
        .defaultRightOption,
        .presetRightCommand,
        .presetOptionSpace,
        .presetControlSpace,
        .presetFnKey
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                IdiolectSectionHeader(
                    coordinator.t("입력 · 단축키", "Input & Keys", ja: "入力・ショートカット", zh: "输入与快捷键"),
                    subtitle: coordinator.t(
                        "전역 호출 키, 반응 속도, 외부 앱 입력 안정성과 시스템 권한을 관리합니다.",
                        "Configure your global Push-to-Talk key, responsiveness, paste reliability, and macOS permissions.",
                        ja: "グローバル呼び出しキー、応答速度、外部アプリへの入力安定性とシステム権限を管理します。",
                        zh: "管理全局按键、响应速度、外部应用输入稳定性及系统权限。"
                    )
                )

                // Card 1: Push-to-Talk Hotkey
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .center, spacing: 14) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(coordinator.t("Push-to-Talk 단축키", "Push-to-Talk Shortcut", ja: "Push-to-Talk ショートカット", zh: "按键说话快捷键"))
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(IdiolectTheme.textPrimary)
                            Text(coordinator.t(
                                "원하는 키 또는 조합을 눌러 바로 지정할 수 있습니다.",
                                "Press any modifier or key combination to bind it instantly.",
                                ja: "任意のキーまたは組み合わせを押してすぐに設定できます。",
                                zh: "按下任意按键或组合键即可立即绑定。"
                            ))
                                .font(.system(size: 11.5))
                                .foregroundStyle(IdiolectTheme.textSecondary)
                        }
                        Spacer()
                        HotkeyRecorderControl(
                            binding: $coordinator.hotkeyBinding,
                            hotkeyManager: coordinator.hotkeyManager
                        )
                    }

                    HStack(spacing: 6) {
                        ForEach(quickPresets, id: \.displayLabel) { preset in
                            let isSelected = (coordinator.hotkeyBinding == preset)
                            Button {
                                coordinator.hotkeyBinding = preset
                            } label: {
                                Text(preset.displayLabel)
                                    .font(.system(size: 11, weight: isSelected ? .semibold : .medium, design: .monospaced))
                                    .foregroundStyle(isSelected ? IdiolectTheme.primaryButtonFg : IdiolectTheme.textSecondary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .contentShape(Rectangle())
                                    .background(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .fill(isSelected ? IdiolectTheme.primaryButtonBg : IdiolectTheme.surfaceInput)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                    .strokeBorder(isSelected ? Color.clear : IdiolectTheme.borderHairline, lineWidth: 1)
                                            )
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Text("조합 단축키(⌥ Space, ⌃ Space)는 macOS Carbon 전역 단축키로 등록되어 권한 상태와 무관하게 외부 앱에서도 즉시 반응합니다. 말하는 중 Esc로 취소할 수 있습니다.")
                        .font(.system(size: 11))
                        .foregroundStyle(IdiolectTheme.textMuted)
                }
                .obsidianCard(padding: 18)

                // Card 2: Timing & Injection Stability
                VStack(alignment: .leading, spacing: 16) {
                    Text("반응 · 붙여넣기 세부 설정")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(IdiolectTheme.textPrimary)

                    HStack(alignment: .center, spacing: 16) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("단독 키 누름 판별 시간")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(IdiolectTheme.textPrimary)
                            Text("단독 수식키를 일반 단축키(⌥+키)와 구분하는 대기 시간")
                                .font(.system(size: 11))
                                .foregroundStyle(IdiolectTheme.textMuted)
                        }
                        Spacer()
                        IdiolectSegmentedControl(
                            options: GraceOption.allCases,
                            selection: Binding(
                                get: { GraceOption(rawValue: coordinator.modifierGraceMs) ?? .standard },
                                set: { coordinator.modifierGraceMs = $0.rawValue }
                            ),
                            label: { $0.label }
                        )
                    }

                    Divider().overlay(IdiolectTheme.borderHairline)

                    HStack(alignment: .center, spacing: 16) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("외부 앱 클립보드 복원 대기")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(IdiolectTheme.textPrimary)
                            Text("Electron·브라우저(안티그래비티, VS Code 등)에 붙여넣기 후 기존 클립보드를 복원하기까지 대기")
                                .font(.system(size: 11))
                                .foregroundStyle(IdiolectTheme.textMuted)
                        }
                        Spacer()
                        IdiolectSegmentedControl(
                            options: ClipboardDelayOption.allCases,
                            selection: Binding(
                                get: { ClipboardDelayOption(rawValue: coordinator.clipboardRestoreDelayMs) ?? .standard },
                                set: { coordinator.clipboardRestoreDelayMs = $0.rawValue }
                            ),
                            label: { $0.label }
                        )
                    }

                    Divider().overlay(IdiolectTheme.borderHairline)

                    HStack(alignment: .center, spacing: 16) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("상태 표시 위치")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(IdiolectTheme.textPrimary)
                            Text("상단 노치에 통합하거나 화면 하단 캡슐로 표시합니다.")
                                .font(.system(size: 11))
                                .foregroundStyle(IdiolectTheme.textMuted)
                        }
                        Spacer()
                        IdiolectSegmentedControl(
                            options: HudPlacement.allCases,
                            selection: $coordinator.hudPlacement,
                            label: { $0.label }
                        )
                    }

                    Divider().overlay(IdiolectTheme.borderHairline)

                    Toggle(isOn: $coordinator.systemEchoCancellationEnabled) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("맥북 스피커 소리 자동 제거 (실시간 AEC)")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(IdiolectTheme.textPrimary)
                            Text("유튜브·음악 소리를 끄지 않고 그대로 들으면서, 시스템 오디오 참조 신호를 이용해 마이크에서 스피커 재생음만 실시간으로 제거합니다.")
                                .font(.system(size: 11))
                                .foregroundStyle(IdiolectTheme.textMuted)
                        }
                    }
                }
                .obsidianCard(padding: 18)

                // Card 3: Live Detection Status & System Permissions
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 8) {
                        Text("권한 및 실시간 감지 상태")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(IdiolectTheme.textPrimary)

                        IdiolectBadge(
                            text: coordinator.hotkeyTransportLabel,
                            tone: coordinator.eventTapActive ? .active : .warning
                        )

                        Spacer()

                        if let lastTrigger = coordinator.lastHotkeyTriggerAt {
                            Text("최근 감지: \(Self.timeFormatter.string(from: lastTrigger))")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(IdiolectTheme.textMuted)
                        }

                        IdiolectGhostButton(title: "다시 확인", systemImage: "arrow.clockwise") {
                            coordinator.refreshPermissions()
                            _ = coordinator.startHotkeyMonitoring()
                        }
                    }

                    VStack(spacing: 8) {
                        permissionRow(
                            title: "손쉬운 사용",
                            detail: "외부 앱 단독 키 감지(CGEventTap) 및 커서 자동 붙여넣기(⌘V)에 필수입니다.",
                            granted: coordinator.accessibilityTrusted,
                            buttonTitle: "설정 열기",
                            action: { coordinator.openAccessibilitySettings() }
                        )

                        permissionRow(
                            title: "입력 모니터링",
                            detail: "단독 수식키 감지를 보조합니다. 손쉬운 사용이 켜져 있으면 대부분 함께 동작합니다.",
                            granted: coordinator.inputMonitoringGranted,
                            isOptional: true,
                            buttonTitle: "설정 열기",
                            action: { coordinator.openInputMonitoringSettings() }
                        )

                        permissionRow(
                            title: "마이크",
                            detail: "Push-to-Talk 키를 누르고 있는 동안에만 오디오를 입력받습니다.",
                            granted: coordinator.microphoneGranted,
                            buttonTitle: coordinator.microphoneGranted ? "설정 열기" : "권한 허용",
                            action: {
                                if coordinator.microphoneGranted {
                                    coordinator.openMicrophoneSettings()
                                } else {
                                    Task { await coordinator.requestAllPermissions() }
                                }
                            }
                        )

                        permissionRow(
                            title: "온디바이스 음성 인식",
                            detail: "Apple SpeechAnalyzer 로컬 한국어·영어 전사에 필요합니다.",
                            granted: coordinator.speechGranted,
                            buttonTitle: coordinator.speechGranted ? "설정 열기" : "권한 허용",
                            action: {
                                if coordinator.speechGranted {
                                    coordinator.openSpeechRecognitionSettings()
                                } else {
                                    Task { await coordinator.requestAllPermissions() }
                                }
                            }
                        )

                        permissionRow(
                            title: "시스템 오디오 참조 (선택)",
                            detail: "스피커 출력음을 끄지 않고 실시간 에코 제거(AEC)를 적용하려면 macOS 시스템 오디오 녹음 권한을 허용하세요.",
                            granted: coordinator.audioCapture.hasObservedSystemAudioReference,
                            isOptional: true,
                            buttonTitle: "설정 열기",
                            action: { coordinator.openSystemAudioSettings() }
                        )
                    }
                }
                .obsidianCard(padding: 18)
            }
            .padding(28)
            .frame(maxWidth: 820, alignment: .leading)
        }
        .background(IdiolectTheme.canvasBg)
        .onAppear {
            coordinator.refreshPermissions()
        }
    }

    private func permissionRow(
        title: String,
        detail: String,
        granted: Bool,
        isOptional: Bool = false,
        buttonTitle: String,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 12) {
            IdiolectStatusDot(tone: granted ? .active : (isOptional ? .muted : .warning))

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(IdiolectTheme.textPrimary)
                    if isOptional && !granted {
                        IdiolectBadge(text: "선택 · 보조", tone: .muted)
                    } else if granted {
                        IdiolectBadge(text: "허용됨", tone: .active)
                    }
                }
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(IdiolectTheme.textMuted)
            }

            Spacer()

            IdiolectSecondaryButton(title: buttonTitle, action: action)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: IdiolectTheme.cornerRadiusControl, style: .continuous)
                .fill(IdiolectTheme.surfaceInput)
                .overlay(
                    RoundedRectangle(cornerRadius: IdiolectTheme.cornerRadiusControl, style: .continuous)
                        .strokeBorder(IdiolectTheme.borderHairline, lineWidth: 1)
                )
        )
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()
}
