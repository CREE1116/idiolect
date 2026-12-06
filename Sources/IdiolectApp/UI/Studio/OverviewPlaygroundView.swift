import SwiftUI

struct OverviewPlaygroundView: View {
    @Bindable var coordinator: DictationCoordinator
    @State private var quickEditText = ""
    @State private var isEditingLast = false
    @State private var editFeedback: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(alignment: .center) {
                    IdiolectSectionHeader(
                        "나의 개인화 상태",
                        subtitle: "\(coordinator.hotkeyBinding.displayLabel) 키를 누르고 말하면 내 어휘와 호흡에 맞춰 입력됩니다."
                    )
                    Spacer()
                    if !(coordinator.accessibilityTrusted && coordinator.microphoneGranted && coordinator.speechGranted) {
                        IdiolectPrimaryButton(title: "권한 연결하기") {
                            Task { await coordinator.requestAllPermissions() }
                        }
                    }
                }

                // Honest Personalization Accumulation Summary (No arbitrary percentage score!)
                let globalVocab = coordinator.recognitionVocab.filter(\.isGlobal).count
                let appVocab = coordinator.recognitionVocab.count - globalVocab
                let userRules = coordinator.snapshot.lexicon.filter { $0.source != .builtinSeed }.count
                let mlxStatus = coordinator.mlxRuntimeStatus

                HStack(spacing: 12) {
                    accumulationTile(
                        title: "사전 어휘 (인식 힌트)",
                        countText: "\(coordinator.recognitionVocab.count)개",
                        detail: "공통 \(globalVocab) · 앱별 \(appVocab)"
                    )
                    accumulationTile(
                        title: "치환 단어장 (Rust)",
                        countText: "\(coordinator.snapshot.lexicon.count)개",
                        detail: "사용자 학습 \(userRules) · 기본 시드"
                    )
                    accumulationTile(
                        title: "발음·습관 적응 (LoRA)",
                        countText: "\(mlxStatus.personalSampleCount)건",
                        detail: mlxStatus.personalLoraActive ? "내 말투·발음 적응 활성" : "8건 누적 시 자동 적응"
                    )
                    accumulationTile(
                        title: "실제 사용 앱",
                        countText: "\(coordinator.snapshot.appOverrides.count)개",
                        detail: coordinator.snapshot.cadence.sampleCount > 0
                            ? "호흡 \(coordinator.snapshot.cadence.sampleCount)회 기록됨"
                            : "앱별 스타일 자동 감지"
                    )
                }

                // Compact Status Strip (Permissions + Engine)
                HStack(spacing: 12) {
                    statusChip(
                        label: "전역 단축키",
                        value: coordinator.eventTapActive ? "정상 (\(coordinator.hotkeyBinding.shortHint))" : "손쉬운 사용 필요",
                        tone: coordinator.eventTapActive ? .active : .warning
                    )
                    statusChip(
                        label: "음성 인식",
                        value: coordinator.speechEngineKind.shortBadge,
                        tone: coordinator.microphoneGranted && coordinator.speechGranted ? .active : .warning
                    )
                    statusChip(
                        label: "문장 정제",
                        value: coordinator.refinementEngineKind == .corePolish ? "Core Polish (<1ms)" : coordinator.refinementEngineKind.title,
                        tone: .active
                    )
                }

                // Last dictation 1-line summary (only shown when available)
                if let last = coordinator.lastDictation {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("방금 입력한 문장")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(IdiolectTheme.textSecondary)
                            IdiolectBadge(text: last.appCategory.displayName)
                            Spacer()
                            Text("\(last.sttMs + last.refineMs)ms")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(IdiolectTheme.textMuted)
                            IdiolectGhostButton(title: isEditingLast ? "닫기" : "고치기") {
                                quickEditText = last.finalText
                                isEditingLast.toggle()
                                editFeedback = nil
                            }
                        }

                        Text(last.finalText)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(IdiolectTheme.textPrimary)
                            .textSelection(.enabled)

                        if isEditingLast {
                            HStack(spacing: 8) {
                                IdiolectTextField(placeholder: "올바른 표현으로 고쳐보세요...", text: $quickEditText) {
                                    commitQuickEdit(original: last.finalText, category: last.appCategory)
                                }
                                IdiolectPrimaryButton(title: "학습 반영") {
                                    commitQuickEdit(original: last.finalText, category: last.appCategory)
                                }
                            }
                        }

                        if let editFeedback {
                            Text(editFeedback)
                                .font(.system(size: 11.5))
                                .foregroundStyle(IdiolectTheme.statusEmerald)
                        }
                    }
                    .obsidianCard(padding: 16)
                }
            }
            .padding(32)
        }
        .onAppear {
            coordinator.refreshPermissions()
        }
        .task {
            await coordinator.refreshMLXStatus()
        }
    }

    private func accumulationTile(title: String, countText: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(IdiolectTheme.textSecondary)
            Text(countText)
                .font(.system(size: 24, weight: .semibold, design: .monospaced))
                .foregroundStyle(IdiolectTheme.textPrimary)
            Text(detail)
                .font(.system(size: 11))
                .foregroundStyle(IdiolectTheme.textMuted)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .obsidianCard(padding: 16)
    }

    private func statusChip(label: String, value: String, tone: IdiolectStatusDot.Tone) -> some View {
        HStack(spacing: 8) {
            IdiolectStatusDot(tone: tone)
            VStack(alignment: .leading, spacing: 1) {
                Text(label)
                    .font(.system(size: 10.5))
                    .foregroundStyle(IdiolectTheme.textMuted)
                Text(value)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(IdiolectTheme.textPrimary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .obsidianCard(cornerRadius: 9, padding: 12)
    }

    private func commitQuickEdit(original: String, category: AppCategory) {
        let trimmed = quickEditText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != original else { return }
        if let ev = coordinator.submitCorrection(injectedText: original, editedText: trimmed, category: category) {
            editFeedback = ev.reason
            isEditingLast = false
        }
    }
}
