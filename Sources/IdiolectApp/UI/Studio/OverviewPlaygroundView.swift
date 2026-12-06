import AppKit
import SwiftUI

struct OverviewPlaygroundView: View {
    @Bindable var coordinator: DictationCoordinator

    @State private var editingItemId: UUID?
    @State private var quickEditText = ""
    @State private var feedbackItemId: UUID?
    @State private var editFeedback: String?
    @State private var copiedItemId: UUID?

    // Interactive dog companion state
    @State private var petCount: Int = 0
    @State private var isPettingHappy: Bool = false
    @State private var petBounce: Bool = false
    @State private var petMessage: String?
    @State private var petResetTask: Task<Void, Never>?

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    private var currentDogMood: IdiolectDogCompanionView.Mood {
        if case .recording = coordinator.phase {
            return .listening
        }
        if coordinator.mlxRuntimeStatus.isTrainingPersonal {
            return .learning
        }
        if isPettingHappy {
            return .happy
        }
        if coordinator.mlxRuntimeStatus.personalLoraActive || coordinator.recentDictations.count >= 2 {
            return .happy
        }
        return .curious
    }

    private var liveMicLevel: Float {
        coordinator.audioLevels.max() ?? 0
    }

    private var companionLine: String {
        if let petMessage {
            return petMessage
        }
        if case .recording = coordinator.phase {
            return "열심히 듣고 있어요..."
        }
        if coordinator.mlxRuntimeStatus.isTrainingPersonal {
            let step = coordinator.mlxRuntimeStatus.personalTrainStep
            let total = max(1, coordinator.mlxRuntimeStatus.personalTrainTotalSteps)
            return "내 발음과 말투에 맞춰 적응하고 있어요 (\(step)/\(total))"
        }
        if coordinator.mlxRuntimeStatus.personalLoraActive {
            return "내 말투와 어휘를 기억하고 있어요. \(coordinator.hotkeyBinding.displayLabel) 키로 바로 말해보세요."
        }
        return "쓰다듬어 보거나, \(coordinator.hotkeyBinding.displayLabel) 키를 누르고 편하게 말해보세요."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if case .available(let info) = coordinator.updateState {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(IdiolectTheme.statusEmerald)
                    Text("새 버전 v\(info.latestVersion) 출시됨")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(IdiolectTheme.textPrimary)
                    Spacer()
                    IdiolectPrimaryButton(title: "다운로드 (.dmg)") {
                        coordinator.openUpdateDownload()
                    }
                }
                .obsidianCard(cornerRadius: 10, padding: 12)
                .padding(.horizontal, 28)
                .padding(.top, 16)
            }

            if let notes = coordinator.unseenReleaseNotes {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Text("v\(notes.version) 업데이트")
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(IdiolectTheme.statusEmerald)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(Capsule().fill(IdiolectTheme.statusEmerald.opacity(0.14)))
                        Text(notes.headline)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(IdiolectTheme.textPrimary)
                            .lineLimit(1)
                        Spacer()
                        Button {
                            coordinator.dismissReleaseNotes()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(IdiolectTheme.textMuted)
                                .padding(4)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("닫기")
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(notes.highlights.prefix(4), id: \.self) { line in
                            HStack(alignment: .top, spacing: 6) {
                                Text("•")
                                    .font(.system(size: 11.5, weight: .bold))
                                    .foregroundStyle(IdiolectTheme.statusEmerald)
                                Text(line)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(IdiolectTheme.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
                .obsidianCard(cornerRadius: 11, padding: 14)
                .padding(.horizontal, 28)
                .padding(.top, 16)
            }

            // Top Companion Header (compact, warm, interactive — zero clutter)
            HStack(spacing: 18) {
                Button {
                    petDog()
                } label: {
                    IdiolectDogCompanionView(
                        mood: currentDogMood,
                        audioLevel: liveMicLevel,
                        size: 74
                    )
                    .scaleEffect(petBounce ? 1.08 : 1.0)
                    .animation(.spring(response: 0.24, dampingFraction: 0.55), value: petBounce)
                }
                .buttonStyle(.plain)
                .help("클릭해서 쓰다듬기")

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text("Idiolect")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(IdiolectTheme.textPrimary)

                        if coordinator.mlxRuntimeStatus.personalLoraActive {
                            Text("내 목소리 적응됨")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(IdiolectTheme.statusEmerald)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(
                                    Capsule()
                                        .fill(IdiolectTheme.statusEmerald.opacity(0.12))
                                )
                        }
                    }

                    Text(companionLine)
                        .font(.system(size: 13))
                        .foregroundStyle(IdiolectTheme.textSecondary)
                        .lineLimit(2)
                        .animation(.easeInOut(duration: 0.2), value: companionLine)

                    // Compact single-line personalization summary (no giant stat boxes, no redundant hotkey/engine chips)
                    HStack(spacing: 12) {
                        compactStat("어휘", "\(coordinator.recognitionVocab.count)")
                        compactStat("치환", "\(coordinator.snapshot.lexicon.count)")
                        compactStat("발음 샘플", "\(coordinator.mlxRuntimeStatus.personalSampleCount)")
                    }
                    .padding(.top, 2)
                }

                Spacer(minLength: 8)

                if !(coordinator.accessibilityTrusted && coordinator.microphoneGranted && coordinator.speechGranted) {
                    IdiolectPrimaryButton(title: "권한 연결하기") {
                        Task { await coordinator.requestAllPermissions() }
                    }
                }
            }
            .obsidianCard(padding: 18)
            .padding(.horizontal, 28)
            .padding(.top, 24)
            .padding(.bottom, 16)

            // Recent Dictations Header
            HStack(alignment: .center) {
                Text("최근 입력 기록")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(IdiolectTheme.textPrimary)

                if !coordinator.recentDictations.isEmpty {
                    Text("\(coordinator.recentDictations.count)")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(IdiolectTheme.textMuted)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(
                            Capsule()
                                .fill(IdiolectTheme.surfaceElevated)
                        )
                }

                Spacer()

                if !coordinator.recentDictations.isEmpty {
                    Button {
                        coordinator.recentDictations.removeAll()
                        editingItemId = nil
                    } label: {
                        Text("기록 비우기")
                            .font(.system(size: 11.5))
                            .foregroundStyle(IdiolectTheme.textMuted)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 10)

            // Scrollable Dictation History Timeline
            if coordinator.recentDictations.isEmpty {
                VStack(spacing: 10) {
                    Spacer()
                    Text("아직 이번 세션의 입력 기록이 없어요")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(IdiolectTheme.textSecondary)
                    Text("\(coordinator.hotkeyBinding.displayLabel) 키를 누르고 아무 앱에서나 말하면 이곳에 차곡차곡 쌓입니다.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(IdiolectTheme.textMuted)
                        .multilineTextAlignment(.center)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 32)
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(coordinator.recentDictations) { item in
                            dictationRow(item)
                        }
                    }
                    .padding(.horizontal, 28)
                    .padding(.bottom, 28)
                }
            }
        }
        .onAppear {
            coordinator.refreshPermissions()
        }
        .task {
            await coordinator.refreshMLXStatus()
            if case .idle = coordinator.updateState {
                coordinator.checkForUpdates(userInitiated: false)
            }
        }
        .onDisappear {
            petResetTask?.cancel()
        }
    }

    @ViewBuilder
    private func dictationRow(_ item: LastDictationSummary) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(item.targetAppName)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(IdiolectTheme.textPrimary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2.5)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(IdiolectTheme.surfaceElevated)
                    )

                Text(Self.timeFormatter.string(from: item.timestamp))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(IdiolectTheme.textMuted)

                if item.sttMs > 0 {
                    Text("\(item.sttMs)ms")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(IdiolectTheme.textMuted)
                }

                Spacer()

                Button {
                    copyText(item)
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: copiedItemId == item.id ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 10.5))
                        Text(copiedItemId == item.id ? "복사됨" : "복사")
                            .font(.system(size: 11))
                    }
                    .foregroundStyle(copiedItemId == item.id ? IdiolectTheme.statusEmerald : IdiolectTheme.textSecondary)
                }
                .buttonStyle(.plain)

                Button {
                    if editingItemId == item.id {
                        editingItemId = nil
                    } else {
                        editingItemId = item.id
                        quickEditText = item.finalText
                        editFeedback = nil
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "pencil")
                            .font(.system(size: 10.5))
                        Text(editingItemId == item.id ? "닫기" : "수정 학습")
                            .font(.system(size: 11))
                    }
                    .foregroundStyle(IdiolectTheme.textSecondary)
                }
                .buttonStyle(.plain)
            }

            Text(item.finalText)
                .font(.system(size: 13.5, weight: .regular))
                .foregroundStyle(IdiolectTheme.textPrimary)
                .lineSpacing(3)
                .textSelection(.enabled)

            if editingItemId == item.id {
                HStack(spacing: 8) {
                    IdiolectTextField(placeholder: "올바른 표현으로 고쳐서 학습시키기...", text: $quickEditText) {
                        commitQuickEdit(item: item)
                    }
                    IdiolectPrimaryButton(title: "반영") {
                        commitQuickEdit(item: item)
                    }
                }
                .padding(.top, 2)
            }

            if feedbackItemId == item.id, let editFeedback {
                Text(editFeedback)
                    .font(.system(size: 11))
                    .foregroundStyle(IdiolectTheme.statusEmerald)
            }
        }
        .obsidianCard(cornerRadius: 11, padding: 14)
    }

    private func compactStat(_ label: String, _ value: String) -> some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(IdiolectTheme.textMuted)
            Text(value)
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(IdiolectTheme.textPrimary)
        }
    }

    private func petDog() {
        petCount += 1
        petBounce = true
        isPettingHappy = true

        let reactions = [
            "기분 좋아요! 오늘도 편하게 말해 주세요.",
            "어휘 \(coordinator.recognitionVocab.count)개, 치환 규칙 \(coordinator.snapshot.lexicon.count)개 잘 챙기고 있어요.",
            "틀린 글자는 아래 기록에서 바로 고쳐주시면 조용히 배워둘게요.",
            "말이 빠르거나 주변이 시끄러워도 끝까지 잘 들어볼게요!",
            "쓰다듬기 \(petCount)회! 이제 진짜 내 말귀를 알아듣는 중이에요."
        ]
        petMessage = reactions[(petCount - 1) % reactions.count]

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
            petBounce = false
        }

        petResetTask?.cancel()
        petResetTask = Task {
            try? await Task.sleep(for: .seconds(3.2))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                isPettingHappy = false
                petMessage = nil
            }
        }
    }

    private func copyText(_ item: LastDictationSummary) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(item.finalText, forType: .string)
        copiedItemId = item.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
            if copiedItemId == item.id {
                copiedItemId = nil
            }
        }
    }

    private func commitQuickEdit(item: LastDictationSummary) {
        let trimmed = quickEditText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != item.finalText else { return }
        if let ev = coordinator.submitCorrection(injectedText: item.finalText, editedText: trimmed, category: item.appCategory) {
            feedbackItemId = item.id
            editFeedback = ev.reason
            editingItemId = nil
        }
    }
}
