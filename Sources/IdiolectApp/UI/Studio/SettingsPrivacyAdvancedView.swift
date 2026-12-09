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
                    coordinator.t("일반 · 개인정보", "General & Privacy", ja: "一般・プライバシー", zh: "通用与隐私"),
                    subtitle: coordinator.t(
                        "앱 표시 언어, 로컬 데이터 보관·내보내기, 그리고 앱 업데이트를 관리합니다.",
                        "Manage app display language, local utterance storage, export tools, and app updates.",
                        ja: "表示言語、ローカルデータの保存・書き出し、アプリのアップデートを管理します。",
                        zh: "管理界面语言、本地听写记录存储与导出以及应用更新。"
                    )
                )

                // Card 1: General & App Utilities
                VStack(alignment: .leading, spacing: 14) {
                    Text(coordinator.t("일반 · 앱 도구", "General & Utilities", ja: "一般・アプリツール", zh: "通用与应用工具"))
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(IdiolectTheme.textPrimary)

                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(coordinator.t("앱 표시 언어", "App UI Language", ja: "表示言語", zh: "界面语言"))
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(IdiolectTheme.textPrimary)
                            Text(coordinator.t("메뉴와 안내 문구의 표시 언어를 선택합니다.", "Choose the interface language for Studio and popovers.", ja: "メニューや案内の表示言語を選択します。", zh: "选择应用界面和提示文案的显示语言。"))
                                .font(.system(size: 11))
                                .foregroundStyle(IdiolectTheme.textMuted)
                        }
                        Spacer()
                        Picker("", selection: $coordinator.uiLanguage) {
                            ForEach(AppUILanguage.allCases) { lang in
                                Text(lang.displayLabel).tag(lang)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 160)
                    }

                    Divider().overlay(IdiolectTheme.borderHairline)

                    utilityRow(
                        title: coordinator.t("초기 설정 가이드", "Initial Setup Guide", ja: "初期設定ガイド", zh: "初始设置向导"),
                        detail: coordinator.t("권한 안내, 단축키 및 목소리 보정 온보딩 화면을 다시 확인합니다.", "Re-open the permissions, shortcut, and voice calibration onboarding.", ja: "権限案内・ショートカット・声のキャリブレーション画面を再度開きます。", zh: "重新打开权限引导、快捷键与声音校准界面。"),
                        buttonTitle: coordinator.t("다시 열기", "Open", ja: "開く", zh: "重新打开"),
                        action: onOpenOnboarding
                    )

                    utilityRow(
                        title: coordinator.t("앱 번들 위치", "App Bundle Location", ja: "アプリバンドルの場所", zh: "应用包位置"),
                        detail: coordinator.t("macOS 손쉬운 사용 목록에 추가할 앱 번들을 Finder에서 바로 엽니다.", "Reveal Idiolect.app in Finder for macOS Accessibility settings.", ja: "macOS アクセシビリティ設定に追加するアプリを Finder で表示します。", zh: "在 Finder 中显示应用包以便添加到 macOS 辅助功能列表。"),
                        buttonTitle: coordinator.t("Finder에서 보기", "Show in Finder", ja: "Finder で表示", zh: "在 Finder 中显示"),
                        action: { coordinator.revealAppInFinder() }
                    )
                }
                .obsidianCard(padding: 18)

                // Card 2: Privacy & Local Utterance History (Opt-in)
                VStack(alignment: .leading, spacing: 12) {
                    Toggle(isOn: Binding(
                        get: { coordinator.snapshot.historyOptIn },
                        set: { coordinator.setHistoryOptIn($0) }
                    )) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(coordinator.t("로컬 발화 기록 저장", "Store Local Dictation History", ja: "ローカル発話履歴を保存", zh: "保存本地听写记录"))
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(IdiolectTheme.textPrimary)
                            Text(coordinator.t(
                                "꺼두면 발화 원문은 입력 즉시 폐기됩니다. 켜도 외부로 전송되지 않고 기기 내 0600 SQLite에만 저장됩니다.",
                                "When off, dictated text is discarded immediately. When on, it stays strictly local in 0600 SQLite.",
                                ja: "オフにすると発話テキストは入力直後に破棄されます。オンでも端末内 SQLite(0600) のみに保存されます。",
                                zh: "关闭时听写文本在输入后立即销毁；开启后也仅保存在本地 0600 SQLite 数据库中。"
                            ))
                                .font(.system(size: 11.5))
                                .foregroundStyle(IdiolectTheme.textMuted)
                        }
                    }
                    .toggleStyle(.switch)

                    Divider().overlay(IdiolectTheme.borderHairline)

                    HStack(spacing: 10) {
                        Text(coordinator.t("저장된 발화 \(coordinator.snapshot.utterances.count)건", "\(coordinator.snapshot.utterances.count) saved utterances", ja: "保存済み発話 \(coordinator.snapshot.utterances.count)件", zh: "已保存 \(coordinator.snapshot.utterances.count) 条记录"))
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(IdiolectTheme.textSecondary)

                        Spacer()

                        IdiolectSecondaryButton(
                            title: coordinator.t("JSONL 내보내기", "Export JSONL", ja: "JSONL 書き出し", zh: "导出 JSONL"),
                            systemImage: "square.and.arrow.up",
                            isDisabled: coordinator.snapshot.utterances.isEmpty
                        ) {
                            if let url = coordinator.exportUtterancesJSONL() {
                                exportedPathMessage = url.lastPathComponent
                            }
                        }

                        IdiolectGhostButton(title: coordinator.t("기록 비우기", "Clear History", ja: "履歴を消去", zh: "清空记录")) {
                            coordinator.clearHistory()
                            exportedPathMessage = nil
                        }
                    }

                    if let exportedPathMessage {
                        Text(coordinator.t("바탕화면에 저장됨: \(exportedPathMessage)", "Saved to Desktop: \(exportedPathMessage)", ja: "デスクトップに保存: \(exportedPathMessage)", zh: "已保存到桌面: \(exportedPathMessage)"))
                            .font(.system(size: 11))
                            .foregroundStyle(IdiolectTheme.statusEmerald)
                    }
                }
                .obsidianCard(padding: 18)

                // Card 3: App Version & GitHub Release Update Check
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(coordinator.t("앱 업데이트", "App Updates", ja: "アップデート", zh: "应用更新"))
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(IdiolectTheme.textPrimary)
                        Spacer()
                        IdiolectSecondaryButton(title: coordinator.t("변경 이력 보기", "Release Notes", ja: "変更履歴", zh: "更新日志")) {
                            showReleaseNotesSheet = true
                        }
                    }

                    let updateDetail: String = {
                        switch coordinator.updateState {
                        case .idle:
                            return coordinator.t(
                                "현재 버전 v\(AppUpdateChecker.currentVersion) · GitHub Releases에서 새 버전을 확인합니다.",
                                "Current version v\(AppUpdateChecker.currentVersion) · Check GitHub Releases for updates.",
                                ja: "現在のバージョン v\(AppUpdateChecker.currentVersion) · GitHub Releases で更新を確認します。",
                                zh: "当前版本 v\(AppUpdateChecker.currentVersion) · 从 GitHub Releases 检查更新。"
                            )
                        case .checking:
                            return coordinator.t("GitHub Releases 확인 중...", "Checking GitHub Releases...", ja: "GitHub Releases を確認中...", zh: "正在检查更新...")
                        case .upToDate(let v):
                            return coordinator.t("현재 최신 버전(v\(v))을 사용 중입니다.", "You are up to date (v\(v)).", ja: "最新バージョン (v\(v)) を使用中です。", zh: "当前已是最新版本 (v\(v))。")
                        case .available(let info):
                            return coordinator.t(
                                "새 버전 v\(info.latestVersion)이 출시되었습니다. (현재 v\(AppUpdateChecker.currentVersion))",
                                "New version v\(info.latestVersion) is available (current v\(AppUpdateChecker.currentVersion)).",
                                ja: "新バージョン v\(info.latestVersion) が利用可能です (現在 v\(AppUpdateChecker.currentVersion))。",
                                zh: "发现新版本 v\(info.latestVersion)（当前 v\(AppUpdateChecker.currentVersion)）。"
                            )
                        case .updating(_, let progress, let status):
                            return "\(status) (\(Int(round(progress * 100)))%)"
                        case .failed(let msg):
                            return msg
                        }
                    }()

                    if case .updating(_, let progress, _) = coordinator.updateState {
                        VStack(alignment: .leading, spacing: 8) {
                            utilityRow(
                                title: "Idiolect v\(AppUpdateChecker.currentVersion)",
                                detail: updateDetail,
                                buttonTitle: coordinator.t("업데이트 중...", "Updating...", ja: "更新中...", zh: "更新中..."),
                                isDisabled: true
                            ) {}
                            ProgressView(value: progress, total: 1.0)
                                .tint(IdiolectTheme.statusEmerald)
                        }
                    } else if case .available = coordinator.updateState {
                        utilityRow(
                            title: "Idiolect v\(AppUpdateChecker.currentVersion)",
                            detail: updateDetail,
                            buttonTitle: coordinator.t("지금 업데이트", "Update Now", ja: "今すぐ更新", zh: "立即更新")
                        ) {
                            coordinator.installAppUpdate()
                        }
                    } else {
                        utilityRow(
                            title: "Idiolect v\(AppUpdateChecker.currentVersion)",
                            detail: updateDetail,
                            buttonTitle: coordinator.updateState == .checking
                                ? coordinator.t("확인 중...", "Checking...", ja: "確認中...", zh: "检查中...")
                                : coordinator.t("업데이트 확인", "Check for Updates", ja: "更新を確認", zh: "检查更新"),
                            isDisabled: coordinator.updateState == .checking
                        ) {
                            coordinator.checkForUpdates(userInitiated: true)
                        }
                    }
                }
                .obsidianCard(padding: 18)
            }
            .padding(28)
            .frame(maxWidth: 820, alignment: .leading)
        }
        .background(IdiolectTheme.canvasBg)
        .sheet(isPresented: $showReleaseNotesSheet) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(coordinator.t("Idiolect 변경 이력", "Idiolect Release Notes", ja: "Idiolect 変更履歴", zh: "Idiolect 更新日志"))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(IdiolectTheme.textPrimary)
                    Spacer()
                    IdiolectSecondaryButton(title: coordinator.t("닫기", "Close", ja: "閉じる", zh: "关闭")) {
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
