import SwiftUI

struct SettingsPrivacyAdvancedView: View {
    @Bindable var coordinator: DictationCoordinator
    @State private var showReleaseNotesSheet = false
    var onOpenOnboarding: () -> Void = {}

    @State private var exportedPathMessage: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                IdiolectSectionHeader(
                    "기록 · 고급",
                    subtitle: "로컬 데이터 보관, 내보내기, 그리고 외부 호환 API 연결을 관리합니다."
                )

                // Card 1: Local Utterance History (Opt-in)
                VStack(alignment: .leading, spacing: 12) {
                    Toggle(isOn: Binding(
                        get: { coordinator.snapshot.historyOptIn },
                        set: { coordinator.setHistoryOptIn($0) }
                    )) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("로컬 발화 기록 저장")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(IdiolectTheme.textPrimary)
                            Text("꺼두면 발화 원문은 입력 즉시 폐기됩니다. 켜도 외부로 전송되지 않고 기기 내 0600 SQLite에만 저장됩니다.")
                                .font(.system(size: 11.5))
                                .foregroundStyle(IdiolectTheme.textMuted)
                        }
                    }

                    HStack(spacing: 10) {
                        Text("저장된 발화 \(coordinator.snapshot.utterances.count)건")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(IdiolectTheme.textSecondary)

                        Spacer()

                        IdiolectSecondaryButton(
                            title: "JSONL 내보내기",
                            systemImage: "square.and.arrow.up",
                            isDisabled: coordinator.snapshot.utterances.isEmpty
                        ) {
                            if let url = coordinator.exportUtterancesJSONL() {
                                exportedPathMessage = url.lastPathComponent
                            }
                        }

                        IdiolectGhostButton(title: "기록 비우기") {
                            coordinator.clearHistory()
                            exportedPathMessage = nil
                        }
                    }

                    if let exportedPathMessage {
                        Text("바탕화면에 저장됨: \(exportedPathMessage)")
                            .font(.system(size: 11))
                            .foregroundStyle(IdiolectTheme.statusEmerald)
                    }
                }
                .obsidianCard(padding: 18)

                // Card 2: Personalization Data & App Utilities
                VStack(alignment: .leading, spacing: 14) {
                    Text("개인화 데이터 · 앱 도구")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(IdiolectTheme.textPrimary)

                    utilityRow(
                        title: "학습 이벤트 로그",
                        detail: "수정 감지 및 오염 차단 이력 \(coordinator.snapshot.learningEvents.count)건 보관 중",
                        buttonTitle: "학습 로그 비우기",
                        isDisabled: coordinator.snapshot.learningEvents.isEmpty,
                        action: { coordinator.clearLearningEvents() }
                    )

                    utilityRow(
                        title: "초기 설정 가이드",
                        detail: "권한 안내 및 단축키 온보딩 화면을 다시 확인합니다.",
                        buttonTitle: "다시 열기",
                        action: onOpenOnboarding
                    )

                    utilityRow(
                        title: "앱 번들 위치",
                        detail: "macOS 손쉬운 사용 목록에 추가할 앱 번들을 Finder에서 바로 엽니다.",
                        buttonTitle: "Finder에서 보기",
                        action: { coordinator.revealAppInFinder() }
                    )
                }
                .obsidianCard(padding: 18)

                // Card 3: External OpenAI-Compatible APIs
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("외부 OpenAI 호환 API (선택 사항)")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(IdiolectTheme.textPrimary)
                        Text("사내/원격 음성 인식 또는 Chat Completions 호환 서버를 직접 연결할 때 사용합니다.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(IdiolectTheme.textMuted)
                    }

                    Divider().overlay(IdiolectTheme.borderHairline)

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("외부 STT (Audio Transcriptions)")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(IdiolectTheme.textPrimary)
                            Spacer()
                            IdiolectSecondaryButton(
                                title: coordinator.speechEngineKind == .openAICompatible ? "사용 중" : "활성화"
                            ) {
                                coordinator.speechEngineKind = .openAICompatible
                            }
                        }
                        IdiolectTextField(placeholder: "STT Endpoint URL", text: $coordinator.openAISTTConfig.baseURL)
                        HStack(spacing: 8) {
                            IdiolectTextField(placeholder: "Model", text: $coordinator.openAISTTConfig.model)
                            IdiolectTextField(placeholder: "API Key", text: $coordinator.openAISTTConfig.apiKey)
                        }
                    }

                    Divider().overlay(IdiolectTheme.borderHairline)

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("외부 문장 정제 (Chat Completions)")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(IdiolectTheme.textPrimary)
                            Spacer()
                            IdiolectSecondaryButton(
                                title: coordinator.refinementEngineKind == .openAICompatible ? "사용 중" : "활성화"
                            ) {
                                coordinator.refinementEngineKind = .openAICompatible
                            }
                        }
                        IdiolectTextField(placeholder: "Chat Completions URL", text: $coordinator.openAIRefineConfig.baseURL)
                        HStack(spacing: 8) {
                            IdiolectTextField(placeholder: "Model", text: $coordinator.openAIRefineConfig.model)
                            IdiolectTextField(placeholder: "API Key", text: $coordinator.openAIRefineConfig.apiKey)
                        }
                    }
                }
                .obsidianCard(padding: 18)

                // Language & Auto-Paired Model
                VStack(alignment: .leading, spacing: 12) {
                    Text(coordinator.t("언어 및 모델 매칭", "Language & Model", ja: "言語・モデル設定", zh: "语言与模型匹配"))
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(IdiolectTheme.textPrimary)

                    HStack {
                        Text(coordinator.t("앱 표시 언어", "App UI Language", ja: "表示言語", zh: "界面语言"))
                            .font(.system(size: 12.5))
                            .foregroundStyle(IdiolectTheme.textSecondary)
                        Spacer()
                        Picker("", selection: $coordinator.uiLanguage) {
                            ForEach(AppUILanguage.allCases) { lang in
                                Text(lang.displayLabel).tag(lang)
                            }
                        }
                        .frame(width: 180)
                    }

                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(coordinator.t("주 받아쓰기 언어", "Primary Dictation Language", ja: "音声入力の言語", zh: "主要语音输入语言"))
                                .font(.system(size: 12.5))
                                .foregroundStyle(IdiolectTheme.textSecondary)
                            Text(coordinator.dictationLanguage.recommendedHFRepo)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(IdiolectTheme.textMuted)
                        }
                        Spacer()
                        Picker("", selection: $coordinator.dictationLanguage) {
                            ForEach(DictationLanguage.allCases) { lang in
                                Text(lang.title).tag(lang)
                            }
                        }
                        .frame(width: 220)
                    }
                }
                .obsidianCard(padding: 18)

                // App Version & GitHub Release Update Check
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("앱 업데이트")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(IdiolectTheme.textPrimary)
                        Spacer()
                        IdiolectSecondaryButton(title: "변경 이력 보기") {
                            showReleaseNotesSheet = true
                        }
                    }

                    let updateDetail: String = {
                        switch coordinator.updateState {
                        case .idle:
                            return "현재 버전 v\(AppUpdateChecker.currentVersion) · GitHub Releases에서 새 버전을 확인합니다."
                        case .checking:
                            return "GitHub Releases 확인 중..."
                        case .upToDate(let v):
                            return "현재 최신 버전(v\(v))을 사용 중입니다."
                        case .available(let info):
                            return "새 버전 v\(info.latestVersion)이 출시되었습니다. (현재 v\(AppUpdateChecker.currentVersion))"
                        case .failed(let msg):
                            return msg
                        }
                    }()

                    if case .available = coordinator.updateState {
                        utilityRow(
                            title: "Idiolect v\(AppUpdateChecker.currentVersion)",
                            detail: updateDetail,
                            buttonTitle: "새 버전 다운로드 (.dmg)"
                        ) {
                            coordinator.openUpdateDownload()
                        }
                    } else {
                        utilityRow(
                            title: "Idiolect v\(AppUpdateChecker.currentVersion)",
                            detail: updateDetail,
                            buttonTitle: coordinator.updateState == .checking ? "확인 중..." : "업데이트 확인",
                            isDisabled: coordinator.updateState == .checking
                        ) {
                            coordinator.checkForUpdates(userInitiated: true)
                        }
                    }
                }
                .obsidianCard(padding: 18)
            }
            .padding(32)
        }
        .sheet(isPresented: $showReleaseNotesSheet) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Idiolect 변경 이력")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(IdiolectTheme.textPrimary)
                    Spacer()
                    IdiolectSecondaryButton(title: "닫기") {
                        showReleaseNotesSheet = false
                    }
                }
                .padding(20)

                Divider().overlay(IdiolectTheme.borderHairline)

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(ReleaseNotesCatalog.all) { entry in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 8) {
                                    Text("v\(entry.version)")
                                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                                        .foregroundStyle(IdiolectTheme.textPrimary)
                                    Text(entry.date)
                                        .font(.system(size: 11.5, design: .monospaced))
                                        .foregroundStyle(IdiolectTheme.textMuted)
                                }
                                Text(entry.headline)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(IdiolectTheme.textPrimary)
                                ForEach(entry.highlights, id: \.self) { item in
                                    HStack(alignment: .top, spacing: 6) {
                                        Text("•")
                                            .foregroundStyle(IdiolectTheme.statusEmerald)
                                        Text(item)
                                            .font(.system(size: 12.5))
                                            .foregroundStyle(IdiolectTheme.textSecondary)
                                    }
                                }
                            }
                            .obsidianCard(cornerRadius: 10, padding: 14)
                        }
                    }
                    .padding(20)
                }
            }
            .frame(width: 520, height: 420)
            .background(IdiolectTheme.surfaceCard)
        }
    }

    private func utilityRow(
        title: String,
        detail: String,
        buttonTitle: String,
        isDisabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(IdiolectTheme.textPrimary)
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(IdiolectTheme.textMuted)
            }
            Spacer()
            IdiolectSecondaryButton(title: buttonTitle, isDisabled: isDisabled, action: action)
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
}
