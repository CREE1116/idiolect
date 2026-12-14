import SwiftUI

struct VoiceAdaptationView: View {
    @Bindable var coordinator: DictationCoordinator
    var onNavigate: (StudioTab) -> Void = { _ in }

    @State private var showRAGMapSheet = false

    private var status: IdiolectMLXRuntimeStatus {
        coordinator.mlxRuntimeStatus
    }

    private var mlxReady: Bool {
        status.runtimeInstalled && status.modelInstalled
    }

    private var autoThreshold: Int {
        DictationCoordinator.personalAutoTrainThreshold
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                IdiolectSectionHeader(
                    coordinator.t("목소리 학습", "Voice Learning", ja: "声の学習", zh: "语音适应"),
                    subtitle: coordinator.t(
                        "내 발음, 말투, 자주 고치는 표현을 기기 안에서만 조용히 익혀 인식 정확도를 높입니다. 원본 음성은 보관하지 않습니다.",
                        "Quietly adapts on-device to your pronunciation, phrasing, and edits without ever storing raw audio.",
                        ja: "発音・話し方・修正のクセを端末内だけで静かに学習し、認識精度を高めます。元音声は保存しません。",
                        zh: "仅在本地静默学习你的发音、表达与纠错习惯，不断提升识别准确率，绝不留存原始音频。"
                    )
                )

                // Card 1: Personal LoRA Adaptation
                personalLoRACard

                // Card 2: Acoustic RAG Voice Memory
                acousticMemoryCard

                // Card 3: Speaking Cadence & Recent Learning Events
                cadenceAndEventsCard
            }
            .padding(28)
            .frame(maxWidth: 840, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .background(IdiolectTheme.canvasBg)
        .task {
            await coordinator.refreshMLXStatus()
        }
        .sheet(isPresented: $showRAGMapSheet) {
            AcousticRAGMapSheet(coordinator: coordinator)
        }
    }

    // MARK: - Card 1: Personal LoRA

    private var personalLoRACard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(coordinator.t("내 발음·말투 적응 (Personal LoRA)", "Personal Voice Adaptation (LoRA)", ja: "発音・話し方適応 (Personal LoRA)", zh: "个人发音与表达适应 (Personal LoRA)"))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(IdiolectTheme.textPrimary)

                        loraStatusBadge
                    }

                    Text(coordinator.t(
                        "평소처럼 말하고 오타를 고치면 음성 특징만 추출해 나만의 소형 어댑터(r=4)를 자동으로 업데이트합니다.",
                        "As you dictate and fix typos, acoustic features update your lightweight personal adapter (r=4) locally.",
                        ja: "普段通り話して誤字を直すだけで、特徴量から専用アダプター(r=4)をローカルで自動更新します。",
                        zh: "日常听写和修正错字时，仅提取声学特征在本地自动更新你的专属轻量适配器 (r=4)。"
                    ))
                    .font(.system(size: 11.5))
                    .foregroundStyle(IdiolectTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 10)

                if coordinator.isPersonalTrainingActive {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.mini)
                        Text(coordinator.t("학습 중...", "Training...", ja: "学習中...", zh: "训练中..."))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(IdiolectTheme.statusEmerald)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6.5)
                    .background(
                        RoundedRectangle(cornerRadius: IdiolectTheme.cornerRadiusControl, style: .continuous)
                            .fill(IdiolectTheme.statusEmerald.opacity(0.12))
                            .overlay(
                                RoundedRectangle(cornerRadius: IdiolectTheme.cornerRadiusControl, style: .continuous)
                                    .strokeBorder(IdiolectTheme.statusEmerald.opacity(0.28), lineWidth: 1)
                            )
                    )
                } else if !mlxReady {
                    IdiolectSecondaryButton(
                        title: coordinator.t("음성 · 엔진 설정", "Speech & Engine", ja: "音声・エンジン設定", zh: "语音与引擎设置"),
                        systemImage: "cpu"
                    ) {
                        onNavigate(.modelSettings)
                    }
                } else {
                    IdiolectPrimaryButton(
                        title: coordinator.t("지금 학습하기", "Train Now", ja: "今すぐ学習", zh: "立即训练"),
                        systemImage: "wand.and.stars",
                        isDisabled: status.personalSampleCount == 0
                    ) {
                        Task { await coordinator.triggerPersonalLoRATraining() }
                    }
                }
            }

            if !mlxReady {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle")
                        .font(.system(size: 12))
                        .foregroundStyle(IdiolectTheme.statusAmber)
                    Text(coordinator.t(
                        "Personal LoRA 적응은 전용 MLX 엔진(Idiolect-ASR 0.6B)에서 동작합니다. 음성 · 엔진 메뉴에서 모델을 확인하세요.",
                        "Personal LoRA requires the dedicated Idiolect-ASR 0.6B MLX engine. Configure it in Speech & Engine.",
                        ja: "Personal LoRA は専用 MLX エンジン (Idiolect-ASR 0.6B) で動作します。音声・エンジン設定をご確認ください。",
                        zh: "Personal LoRA 需要专属 MLX 引擎 (Idiolect-ASR 0.6B)。请前往「语音与引擎」确认模型。"
                    ))
                    .font(.system(size: 11.5))
                    .foregroundStyle(IdiolectTheme.textSecondary)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: IdiolectTheme.cornerRadiusControl, style: .continuous)
                        .fill(IdiolectTheme.statusAmber.opacity(0.08))
                )
            } else if coordinator.speechEngineKind != .idiolectMLX {
                HStack(spacing: 8) {
                    Image(systemName: "lightbulb")
                        .font(.system(size: 12))
                        .foregroundStyle(IdiolectTheme.statusAmber)
                    Text(coordinator.t(
                        "현재 기본(Apple 온디바이스) 엔진을 사용 중입니다. 학습된 목소리 적응은 MLX 엔진 선택 시 적용됩니다.",
                        "You are currently using Apple On-Device. Switch to the MLX engine to apply personal voice adaptation.",
                        ja: "現在 Apple オンデバイスを使用中です。学習した声の適応は MLX エンジン選択時に有効になります。",
                        zh: "当前正在使用 Apple 端侧引擎。切换为 MLX 引擎后即可应用个性化声音适应。"
                    ))
                    .font(.system(size: 11.5))
                    .foregroundStyle(IdiolectTheme.textSecondary)
                    Spacer()
                    IdiolectGhostButton(title: coordinator.t("전환하러 가기", "Switch", ja: "切替へ", zh: "去切换")) {
                        onNavigate(.modelSettings)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: IdiolectTheme.cornerRadiusControl, style: .continuous)
                        .fill(IdiolectTheme.surfaceInput)
                )
            }

            if let err = coordinator.mlxLastError, !err.isEmpty {
                Text(err)
                    .font(.system(size: 11.5))
                    .foregroundStyle(IdiolectTheme.statusCoral)
            }

            // Live Training Progress Panel
            if coordinator.isPersonalTrainingActive {
                let step = status.personalTrainStep
                let total = status.personalTrainTotalSteps
                let pct = total > 0 ? Int(round(coordinator.personalTrainingProgress * 100)) : 0
                let loss = status.personalTrainLoss

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        HStack(spacing: 6) {
                            ProgressView()
                                .controlSize(.mini)
                            Text(coordinator.t(
                                "로컬 Personal LoRA 학습 진행 중",
                                "Training Personal LoRA locally",
                                ja: "ローカル Personal LoRA 学習中",
                                zh: "正在本地训练 Personal LoRA"
                            ))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(IdiolectTheme.statusEmerald)
                        }
                        Spacer()
                        if total > 0 {
                            Text("\(step)/\(total) step · \(pct)%")
                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(IdiolectTheme.textPrimary)
                            if loss > 0 {
                                Text(String(format: "· loss %.3f", loss))
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(IdiolectTheme.textMuted)
                            }
                        } else {
                            Text(coordinator.t("학습 준비 중...", "Preparing...", ja: "準備中...", zh: "准备中..."))
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(IdiolectTheme.textSecondary)
                        }
                    }

                    if total > 0 {
                        ProgressView(value: coordinator.personalTrainingProgress, total: 1.0)
                            .tint(IdiolectTheme.statusEmerald)
                    } else {
                        ProgressView()
                            .progressViewStyle(.linear)
                            .tint(IdiolectTheme.statusEmerald)
                    }

                    Text(coordinator.t(
                        "백그라운드에서 조용히 진행되며 완료되면 모델에 즉시 반영됩니다. 학습 중에도 받아쓰기를 계속할 수 있어요.",
                        "Runs quietly in the background and hot-reloads upon completion. You can keep dictating normally.",
                        ja: "バックグラウンドで静かに進行し、完了後すぐに反映されます。学習中も音声入力を使えます。",
                        zh: "训练在后台静默运行，完成后自动热加载，期间仍可正常听写。"
                    ))
                    .font(.system(size: 11))
                    .foregroundStyle(IdiolectTheme.textMuted)
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: IdiolectTheme.cornerRadiusControl, style: .continuous)
                        .fill(IdiolectTheme.statusEmerald.opacity(0.08))
                        .overlay(
                            RoundedRectangle(cornerRadius: IdiolectTheme.cornerRadiusControl, style: .continuous)
                                .strokeBorder(IdiolectTheme.statusEmerald.opacity(0.32), lineWidth: 1)
                        )
                )
            } else if coordinator.recentlyCompletedPersonalTraining {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(IdiolectTheme.statusEmerald)
                    Text(coordinator.t(
                        "내 목소리 적응 학습이 완료되어 모델에 즉시 반영되었습니다.",
                        "Personal voice adaptation finished and is now active.",
                        ja: "声の適応学習が完了し、モデルに反映されました。",
                        zh: "个人声音适应训练已完成并已即时生效。"
                    ))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(IdiolectTheme.statusEmerald)
                    Spacer()
                }
                .padding(11)
                .background(
                    RoundedRectangle(cornerRadius: IdiolectTheme.cornerRadiusControl, style: .continuous)
                        .fill(IdiolectTheme.statusEmerald.opacity(0.10))
                )
            }

            Divider().overlay(IdiolectTheme.borderHairline)

            // Sample accumulation progress & metrics
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text(coordinator.t("다음 자동 학습까지", "Next auto-adaptation", ja: "次の自動学習まで", zh: "距离下次自动适应"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(IdiolectTheme.textPrimary)

                    Spacer()

                    Text("\(min(status.personalPendingCount, autoThreshold)) / \(autoThreshold)" + coordinator.t("건", " samples", ja: "件", zh: " 条"))
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(status.personalPendingCount >= autoThreshold ? IdiolectTheme.statusEmerald : IdiolectTheme.textSecondary)
                }

                // Segmented 8-step meter
                HStack(spacing: 4) {
                    ForEach(0..<autoThreshold, id: \.self) { idx in
                        Capsule(style: .continuous)
                            .fill(idx < status.personalPendingCount ? IdiolectTheme.statusEmerald : IdiolectTheme.surfaceInput)
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(
                                        idx < status.personalPendingCount ? Color.clear : IdiolectTheme.borderHairline,
                                        lineWidth: 0.7
                                    )
                            )
                            .frame(height: 6)
                    }
                }

                HStack(spacing: 16) {
                    metricChip(
                        label: coordinator.t("누적 샘플", "Total Samples", ja: "累計サンプル", zh: "累计样本"),
                        value: "\(status.personalSampleCount)" + coordinator.t("건", "", ja: "件", zh: "条")
                    )
                    metricChip(
                        label: coordinator.t("미반영", "Pending", ja: "未反映", zh: "待适应"),
                        value: "\(status.personalPendingCount)" + coordinator.t("건", "", ja: "件", zh: "条")
                    )
                    metricChip(
                        label: coordinator.t("최근 적응", "Last Adapted", ja: "最終適応", zh: "上次适应"),
                        value: status.lastPersonalTrainAt.isEmpty
                            ? coordinator.t("아직 없음", "Not yet", ja: "まだなし", zh: "尚未训练")
                            : status.lastPersonalTrainAt
                    )
                    Spacer()
                    IdiolectGhostButton(
                        title: coordinator.t("새로고침", "Refresh", ja: "更新", zh: "刷新"),
                        systemImage: "arrow.clockwise"
                    ) {
                        Task { await coordinator.refreshMLXStatus() }
                    }
                }
            }
        }
        .obsidianCard(padding: 18)
    }

    @ViewBuilder
    private var loraStatusBadge: some View {
        if coordinator.isPersonalTrainingActive {
            IdiolectBadge(text: coordinator.t("학습 중", "Training", ja: "学習中", zh: "训练中"), tone: .active)
        } else if status.personalLoraActive {
            IdiolectBadge(text: coordinator.t("적응됨 (r=4)", "Active (r=4)", ja: "適応済み (r=4)", zh: "已适应 (r=4)"), tone: .active)
        } else if !mlxReady {
            IdiolectBadge(text: coordinator.t("MLX 필요", "MLX Required", ja: "MLX 必要", zh: "需 MLX"), tone: .warning)
        } else {
            IdiolectBadge(text: coordinator.t("수집 대기", "Collecting", ja: "収集中", zh: "收集中"), tone: .muted)
        }
    }

    // MARK: - Card 2: Acoustic RAG Memory

    private var acousticMemoryCard: some View {
        HStack(spacing: 16) {
            Image(systemName: "point.3.connected.trianglepath.dotted")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(IdiolectTheme.statusEmerald)
                .frame(width: 40, height: 40)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(IdiolectTheme.statusEmerald.opacity(0.11))
                )

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(coordinator.t("발음 벡터 기억 (Acoustic RAG)", "Acoustic Vector Memory", ja: "発音ベクトル記憶 (Acoustic RAG)", zh: "发音向量记忆 (Acoustic RAG)"))
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(IdiolectTheme.textPrimary)

                    Text("\(status.acousticRagCount)" + coordinator.t("개 기억", " stored", ja: "件", zh: " 条"))
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(IdiolectTheme.statusEmerald)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(IdiolectTheme.statusEmerald.opacity(0.12)))
                }

                Text(coordinator.t(
                    "특유의 발음·고유명사 소리를 벡터로 기억해두고, 비슷한 소리가 들릴 때 실시간으로 가장 가까운 단어를 찾아 보정합니다.",
                    "Remembers how you pronounce specific names and terms, retrieving close acoustic matches in real time.",
                    ja: "固有の発音パターンをベクトル記憶し、似た音が聞こえた際にリアルタイムで最も近い単語を補完します。",
                    zh: "以声学向量记住你独特的词汇发音，说话时实时检索最相近的词汇进行精准纠偏。"
                ))
                .font(.system(size: 11.5))
                .foregroundStyle(IdiolectTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            HStack(spacing: 8) {
                if status.acousticRagCount > 0 {
                    IdiolectGhostButton(
                        title: coordinator.t("비우기", "Clear", ja: "消去", zh: "清空")
                    ) {
                        Task { await coordinator.clearAcousticRAG() }
                    }
                }

                IdiolectSecondaryButton(
                    title: coordinator.t("발음 맵 탐색", "Explore Map", ja: "マップを見る", zh: "查看图谱"),
                    systemImage: "sparkles"
                ) {
                    showRAGMapSheet = true
                }
            }
        }
        .obsidianCard(padding: 18)
    }

    // MARK: - Card 3: Cadence & Recent Learning Events

    private var cadenceAndEventsCard: some View {
        let cadence = coordinator.snapshot.cadence
        let events = Array(coordinator.snapshot.learningEvents.prefix(8))

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(coordinator.t("말하기 리듬 · 자동 수정 학습 기록", "Speaking Rhythm & Edit Learning Log", ja: "話し方のリズム・自動学習ログ", zh: "语速节奏与自动纠错学习记录"))
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(IdiolectTheme.textPrimary)
                    Text(coordinator.t(
                        "발화 호흡(쉼표 타이밍)과 받아쓰기 후 고친 표현이 어떻게 반영·차단되었는지 확인합니다.",
                        "Tracks your natural pause cadence and how post-dictation edits were learned or guarded.",
                        ja: "話の間（句読点タイミング）と、入力後の修正がどう学習・保護されたかを確認できます。",
                        zh: "查看你的自然停顿节奏，以及听写后手动修改的词汇是如何被学习或过滤的。"
                    ))
                    .font(.system(size: 11.5))
                    .foregroundStyle(IdiolectTheme.textSecondary)
                }

                Spacer()

                if !coordinator.snapshot.learningEvents.isEmpty {
                    IdiolectGhostButton(title: coordinator.t("로그 비우기", "Clear Log", ja: "ログを消去", zh: "清空日志")) {
                        coordinator.clearLearningEvents()
                    }
                }
            }

            // Cadence summary strip
            HStack(spacing: 16) {
                metricChip(
                    label: coordinator.t("리듬 분석", "Cadence Samples", ja: "リズム分析", zh: "节奏样本"),
                    value: "\(cadence.sampleCount)" + coordinator.t("회", "", ja: "回", zh: "次")
                )
                metricChip(
                    label: coordinator.t("평균 휴지", "Median Pause", ja: "平均ポーズ", zh: "平均停顿"),
                    value: "\(Int(cadence.medianPauseMs))ms"
                )
                metricChip(
                    label: coordinator.t("쉼표 기준", "Comma Split", ja: "読点しきい値", zh: "逗号阈值"),
                    value: "\(Int(cadence.commaPauseThresholdMs))ms"
                )
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: IdiolectTheme.cornerRadiusControl, style: .continuous)
                    .fill(IdiolectTheme.surfaceInput)
            )

            Divider().overlay(IdiolectTheme.borderHairline)

            if events.isEmpty {
                Text(coordinator.t(
                    "아직 감지된 수정 학습 이력이 없습니다. 받아쓰기 후 틀린 단어를 고치면 자동으로 분석해 이곳에 기록됩니다.",
                    "No edit-learning events yet. Fix a typo after dictation and Idiolect will analyze and log it here.",
                    ja: "まだ修正学習の履歴はありません。入力後に誤字を直すと自動で分析されここに表示されます。",
                    zh: "暂无纠错学习记录。听写后修改错字时，系统会自动分析并记录于此。"
                ))
                .font(.system(size: 11.5))
                .foregroundStyle(IdiolectTheme.textMuted)
                .padding(.vertical, 6)
            } else {
                VStack(spacing: 6) {
                    ForEach(events) { ev in
                        learningEventRow(ev)
                    }
                }
            }
        }
        .obsidianCard(padding: 18)
    }

    private func learningEventRow(_ ev: LearningEvent) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    if !ev.beforeTerm.isEmpty && !ev.afterTerm.isEmpty {
                        Text(ev.beforeTerm)
                            .font(.system(size: 12))
                            .foregroundStyle(IdiolectTheme.textMuted)
                        Image(systemName: "arrow.right")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(IdiolectTheme.textMuted)
                        Text(ev.afterTerm)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(IdiolectTheme.textPrimary)
                    } else {
                        Text(ev.editedText)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(IdiolectTheme.textPrimary)
                            .lineLimit(1)
                    }
                    eventDecisionBadge(ev)
                }

                if !ev.reason.isEmpty {
                    Text(ev.reason)
                        .font(.system(size: 10.5))
                        .foregroundStyle(IdiolectTheme.textMuted)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            if !ev.undone {
                if ev.decision == .pendingCandidate {
                    IdiolectPrimaryButton(title: coordinator.t("승인", "Approve", ja: "承認", zh: "批准")) {
                        coordinator.resolveLearningEvent(id: ev.id, action: "approve")
                    }
                } else if ev.decision == .autoApplied {
                    IdiolectGhostButton(title: coordinator.t("되돌리기", "Undo", ja: "戻す", zh: "撤销")) {
                        coordinator.resolveLearningEvent(id: ev.id, action: "undo")
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: IdiolectTheme.cornerRadiusControl, style: .continuous)
                .fill(IdiolectTheme.surfaceInput)
                .overlay(
                    RoundedRectangle(cornerRadius: IdiolectTheme.cornerRadiusControl, style: .continuous)
                        .strokeBorder(IdiolectTheme.borderHairline, lineWidth: 0.8)
                )
        )
    }

    @ViewBuilder
    private func eventDecisionBadge(_ ev: LearningEvent) -> some View {
        if ev.undone {
            IdiolectBadge(text: coordinator.t("취소됨", "Undone", ja: "取消済", zh: "已撤销"), tone: .muted)
        } else {
            switch ev.decision {
            case .autoApplied:
                IdiolectBadge(text: coordinator.t("자동 반영", "Learned", ja: "自動反映", zh: "已自动学习"), tone: .active)
            case .pendingCandidate:
                IdiolectBadge(text: coordinator.t("승인 대기", "Pending", ja: "承認待ち", zh: "待确认"), tone: .warning)
            case .rejectedThoughtChange:
                IdiolectBadge(text: coordinator.t("오염 차단", "Guarded", ja: "保護除外", zh: "已防污染拦截"), tone: .muted)
            case .noOp:
                IdiolectBadge(text: coordinator.t("변화 없음", "No-op", ja: "変更なし", zh: "无变更"), tone: .muted)
            }
        }
    }

    private func metricChip(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(IdiolectTheme.textMuted)
            Text(value)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(IdiolectTheme.textPrimary)
        }
    }
}
