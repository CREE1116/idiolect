import AppKit
import SwiftUI

struct SettingsModelsView: View {
    @Bindable var coordinator: DictationCoordinator

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                IdiolectSectionHeader(
                    "음성 · 모델",
                    subtitle: "가벼운 기본(Apple 온디바이스)과 전용 파인튜닝(Idiolect-ASR 0.6B MLX) 두 가지 모드 중 선택합니다."
                )

                // Card 1: 2-Mode Speech Engine Selector
                VStack(alignment: .leading, spacing: 10) {
                    Text("음성 엔진 모드")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(IdiolectTheme.textPrimary)

                    modeCard(
                        selected: coordinator.speechEngineKind == .appleOnDevice,
                        name: "기본 · Apple 온디바이스",
                        runtimeBadge: "macOS 내장 ANE · 0 MB · 실시간 자막",
                        summary: "메모리 상주 없이 즉시 동작하며 실시간 노치 자막과 Rust 내장 후처리(<1ms)를 결합합니다.",
                        onSelect: { coordinator.speechEngineKind = .appleOnDevice },
                        trailing: {
                            if coordinator.speechEngineKind == .appleOnDevice {
                                IdiolectBadge(text: "사용 중", tone: .active)
                            }
                        }
                    )

                    let st = coordinator.mlxRuntimeStatus
                    modeCard(
                        selected: coordinator.speechEngineKind == .idiolectMLX,
                        name: "고급 · Idiolect-ASR 0.6B (전용 MLX)",
                        runtimeBadge: "8-bit MLX · \(st.modelSizeLabel) · 1-pass 정제",
                        summary: "군소리 제거·문장부호·한영 혼용을 단일 모델 1-pass로 처리하는 전용 파인튜닝 엔진입니다.",
                        onSelect: {
                            if st.runtimeInstalled && st.modelInstalled {
                                coordinator.speechEngineKind = .idiolectMLX
                            }
                        },
                        trailing: {
                            if coordinator.speechEngineKind == .idiolectMLX {
                                IdiolectBadge(
                                    text: coordinator.isWarmingUpMLX ? "로딩 중..." : (st.modelLoaded ? "상주 중" : "사용 중"),
                                    tone: .active
                                )
                            } else if st.runtimeInstalled && st.modelInstalled {
                                IdiolectBadge(text: "준비됨", tone: .active)
                            } else {
                                IdiolectBadge(text: "모델 필요", tone: .warning)
                            }
                        }
                    )
                }

                // Card 2: Dedicated MLX Runtime & Advanced Options
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Idiolect-ASR 전용 MLX 런타임")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(IdiolectTheme.textPrimary)
                            Text("모델: \(coordinator.mlxRuntimeStatus.modelName) (\(coordinator.mlxRuntimeStatus.modelSizeLabel))")
                                .font(.system(size: 11.5))
                                .foregroundStyle(IdiolectTheme.textMuted)
                        }
                        Spacer()
                        runtimeStatusBadge
                    }

                    if let err = coordinator.mlxLastError, !err.isEmpty {
                        Text(err)
                            .font(.system(size: 11.5))
                            .foregroundStyle(IdiolectTheme.statusCoral)
                    }

                    Divider().overlay(IdiolectTheme.borderHairline)

                    Toggle(isOn: Binding(
                        get: { coordinator.idiolectMLXConfig.vocabBiasingEnabled },
                        set: { coordinator.idiolectMLXConfig.vocabBiasingEnabled = $0 }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("개인 단어장 실시간 바이어싱 (vocab=)")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(IdiolectTheme.textPrimary)
                            Text("개인화 단어장에 등록된 용어를 추론 컨텍스트에 자동 주입해 한영 표기 정확도를 높입니다.")
                                .font(.system(size: 11.5))
                                .foregroundStyle(IdiolectTheme.textSecondary)
                        }
                    }
                    .toggleStyle(.switch)

                    Toggle(isOn: Binding(
                        get: { coordinator.idiolectMLXConfig.structuredModeEnabled },
                        set: { coordinator.idiolectMLXConfig.structuredModeEnabled = $0 }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("발화 구조화 모드 (옵션 · mode=structured)")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(IdiolectTheme.textPrimary)
                            Text("첫째·둘째 같은 나열 발화를 불릿 리스트로 정리합니다. 평소에는 꺼두는 것을 권장합니다.")
                                .font(.system(size: 11.5))
                                .foregroundStyle(IdiolectTheme.textSecondary)
                        }
                    }
                    .toggleStyle(.switch)

                    Divider().overlay(IdiolectTheme.borderHairline)

                    HStack(spacing: 8) {
                        if coordinator.mlxRuntimeStatus.modelLoaded {
                            IdiolectGhostButton(title: "절전(메모리 해제)", systemImage: "moon") {
                                Task { await coordinator.sleepMLXRuntime() }
                            }
                        } else if coordinator.mlxRuntimeStatus.runtimeInstalled && coordinator.mlxRuntimeStatus.modelInstalled {
                            IdiolectPrimaryButton(
                                title: coordinator.isWarmingUpMLX ? "적재 중..." : "런타임 워밍업",
                                systemImage: "bolt.fill",
                                isDisabled: coordinator.isWarmingUpMLX
                            ) {
                                Task { await coordinator.warmupMLXRuntime() }
                            }
                        }

                        IdiolectGhostButton(title: "상태 새로고침", systemImage: "arrow.clockwise") {
                            Task { await coordinator.refreshMLXStatus() }
                        }

                        IdiolectGhostButton(title: "모델 폴더 열기", systemImage: "folder") {
                            coordinator.openModelsFolder()
                        }

                        Spacer()

                        if coordinator.mlxRuntimeStatus.lastLatencyMs > 0 {
                            Text("최근 추론 \(Int(coordinator.mlxRuntimeStatus.lastLatencyMs))ms")
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(IdiolectTheme.textMuted)
                        }
                    }

                    Divider().overlay(IdiolectTheme.borderHairline)

                    // Silent Self-Improving Personal LoRA status
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text("내 발음·말투·습관 적응 (Personal LoRA)")
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundStyle(IdiolectTheme.textPrimary)
                                    IdiolectBadge(
                                        text: coordinator.mlxRuntimeStatus.isTrainingPersonal
                                            ? "학습 중"
                                            : (coordinator.mlxRuntimeStatus.personalLoraActive ? "활성 (r=4)" : "대기"),
                                        tone: coordinator.mlxRuntimeStatus.personalLoraActive || coordinator.mlxRuntimeStatus.isTrainingPersonal ? .active : .muted
                                    )
                                }
                                let lastAt = coordinator.mlxRuntimeStatus.lastPersonalTrainAt
                                Text(
                                    "누적 샘플 \(coordinator.mlxRuntimeStatus.personalSampleCount)건 · 미반영 \(coordinator.mlxRuntimeStatus.personalPendingCount)건"
                                        + (lastAt.isEmpty ? " (8건 누적 시 자동 적응, 원본 음성 미보관)" : " · 최근 적응 \(lastAt)")
                                )
                                .font(.system(size: 11))
                                .foregroundStyle(IdiolectTheme.textSecondary)
                            }
                            Spacer()
                            if coordinator.mlxRuntimeStatus.personalSampleCount > 0 {
                                IdiolectGhostButton(
                                    title: coordinator.mlxRuntimeStatus.isTrainingPersonal ? "학습 중..." : "지금 학습",
                                    systemImage: "wand.and.stars"
                                ) {
                                    Task { await coordinator.triggerPersonalLoRATraining() }
                                }
                            }
                        }

                        if coordinator.mlxRuntimeStatus.isTrainingPersonal {
                            let step = coordinator.mlxRuntimeStatus.personalTrainStep
                            let total = max(1, coordinator.mlxRuntimeStatus.personalTrainTotalSteps)
                            let loss = coordinator.mlxRuntimeStatus.personalTrainLoss
                            VStack(alignment: .leading, spacing: 4) {
                                ProgressView(value: Double(min(step, total)), total: Double(total))
                                    .tint(IdiolectTheme.statusEmerald)
                                HStack {
                                    Text("로컬 Personal LoRA 학습 진행 중 (\(step)/\(total) step)")
                                        .font(.system(size: 10.5, weight: .medium))
                                        .foregroundStyle(IdiolectTheme.statusEmerald)
                                    Spacer()
                                    if loss > 0 {
                                        Text(String(format: "loss %.3f", loss))
                                            .font(.system(size: 10.5, design: .monospaced))
                                            .foregroundStyle(IdiolectTheme.textMuted)
                                    }
                                }
                            }
                        }
                    }
                }
                .obsidianCard()

                // Card 3: Deterministic Rust 1st-Layer Polish
                VStack(alignment: .leading, spacing: 10) {
                    Text("1층 후처리 (Rust 내장 · <1ms)")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(IdiolectTheme.textPrimary)

                    Text("단어장 퍼지/연음 치환, 한영 조사 자동 보정, 문장부호 정리를 로컬에서 즉시 적용합니다.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(IdiolectTheme.textSecondary)

                    HStack(spacing: 8) {
                        IdiolectGhostButton(
                            title: coordinator.refinementEngineKind == .corePolish ? "Idiolect Core 활성" : "Idiolect Core 켜기",
                            systemImage: "sparkles"
                        ) {
                            coordinator.refinementEngineKind = .corePolish
                        }

                        IdiolectGhostButton(
                            title: coordinator.refinementEngineKind == .off ? "후처리 꺼짐" : "후처리 끄기 (원문)",
                            systemImage: "minus.circle"
                        ) {
                            coordinator.refinementEngineKind = .off
                        }

                        Spacer()
                        IdiolectBadge(
                            text: coordinator.refinementEngineKind == .off ? "Off" : "활성 (<1ms)",
                            tone: coordinator.refinementEngineKind == .off ? .muted : .active
                        )
                    }
                }
                .obsidianCard()
            }
            .padding(24)
            .frame(maxWidth: 820, alignment: .leading)
        }
        .background(IdiolectTheme.canvasBg)
        .task {
            await coordinator.refreshMLXStatus()
        }
    }

    @ViewBuilder
    private var runtimeStatusBadge: some View {
        let st = coordinator.mlxRuntimeStatus
        if coordinator.isWarmingUpMLX {
            IdiolectBadge(text: "모델 적재 중", tone: .active)
        } else if st.modelLoaded {
            IdiolectBadge(text: "상주 준비됨", tone: .active)
        } else if st.daemonRunning {
            IdiolectBadge(text: "절전 대기", tone: .muted)
        } else if st.runtimeInstalled && st.modelInstalled {
            IdiolectBadge(text: "설치됨 (미실행)", tone: .muted)
        } else {
            IdiolectBadge(text: "모델 미설치", tone: .warning)
        }
    }

    private func modeCard<Trailing: View>(
        selected: Bool,
        name: String,
        runtimeBadge: String,
        summary: String,
        onSelect: @escaping () -> Void,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                .font(.system(size: 14))
                .foregroundStyle(selected ? IdiolectTheme.statusEmerald : IdiolectTheme.textMuted)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(name)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(IdiolectTheme.textPrimary)
                    Text(runtimeBadge)
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(IdiolectTheme.textMuted)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(IdiolectTheme.surfaceElevated, in: Capsule())
                }
                Text(summary)
                    .font(.system(size: 11.5))
                    .foregroundStyle(IdiolectTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 10)
            trailing()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            selected ? IdiolectTheme.surfaceElevated : IdiolectTheme.surfaceCard,
            in: RoundedRectangle(cornerRadius: IdiolectTheme.cornerRadiusCard, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: IdiolectTheme.cornerRadiusCard, style: .continuous)
                .stroke(selected ? IdiolectTheme.borderFocus : IdiolectTheme.borderHairline, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
    }
}
