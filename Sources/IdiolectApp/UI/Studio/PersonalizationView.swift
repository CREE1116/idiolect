import AppKit
import SwiftUI

struct PersonalizationView: View {
    @Bindable var coordinator: DictationCoordinator

    enum ScopeSelection: Hashable {
        case global
        case app(String) // bundleId
    }

    enum SortMode: String, CaseIterable {
        case recent = "최신순"
        case alphabetical = "가나다순"
    }

    private enum UnifiedWordItem: Identifiable {
        case vocab(RecognitionVocabEntry)
        case correction(LexiconEntry)

        var id: String {
            switch self {
            case .vocab(let e): return "v-\(e.id.uuidString)"
            case .correction(let e): return "c-\(e.id)"
            }
        }

        var primaryText: String {
            switch self {
            case .vocab(let e): return e.term
            case .correction(let e):
                return e.preference == .hangul ? e.hangulForm : e.englishForm
            }
        }

        var searchBlob: String {
            switch self {
            case .vocab(let e):
                return "\(e.term) \(e.appName)".lowercased()
            case .correction(let e):
                return "\(e.spokenForms.joined(separator: " ")) \(e.englishForm) \(e.hangulForm)".lowercased()
            }
        }
    }

    @State private var selection: ScopeSelection = .global
    @State private var sortMode: SortMode = .recent
    @State private var searchText = ""
    @State private var showBuiltinSeeds = false

    // Unified "+ 단어 추가" inputs
    @State private var newWord = ""
    @State private var newMisheard = ""

    // Inline editing for recognition words
    @State private var editingVocabId: UUID?
    @State private var editingVocabText = ""

    // Global custom fillers
    @State private var newFiller = ""

    // Add app popover
    @State private var showAddAppPopover = false

    // Highlight newly learned items until user switches away
    @State private var highlightedVocabIds: Set<UUID> = []
    @State private var highlightedLexiconIds: Set<Int64> = []

    private var activeScopeKey: String {
        switch selection {
        case .global: return RecognitionVocabEntry.globalScopeKey
        case .app(let bundleId): return bundleId
        }
    }

    private func consumeUnseenForCurrentView() {
        highlightedVocabIds = coordinator.consumeUnseenVocab(scopeKey: activeScopeKey)
        highlightedLexiconIds = coordinator.consumeUnseenLexicon(scopeKey: activeScopeKey)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            IdiolectSectionHeader(
                coordinator.t("단어 · 문체", "Words & Style", ja: "単語・スタイル", zh: "词库与文风"),
                subtitle: coordinator.t(
                    "자주 쓰는 단어와 고친 표현이 앱별로 차곡차곡 쌓이고, 앱별 전용 문체와 습관어를 함께 관리합니다.",
                    "Manage your personal words, corrections, fillers, and per-app writing tone. Reused terms auto-promote to Global.",
                    ja: "よく使う単語・修正表現・アプリ別スタイルをまとめて管理します。複数アプリで使われた単語は自動で共通に昇格します。",
                    zh: "按应用管理个人词库、纠错规则与专属文风，跨应用高频词会自动提升为全局词库。"
                )
            )
            .padding(.horizontal, 28)
            .padding(.top, 24)
            .padding(.bottom, 16)

            Divider().overlay(IdiolectTheme.borderHairline)

            HStack(spacing: 0) {
                masterSidebar
                    .frame(width: 218)

                Divider().overlay(IdiolectTheme.borderHairline)

                detailPane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear {
            consumeUnseenForCurrentView()
        }
        .onChange(of: selection) { _, _ in
            editingVocabId = nil
            searchText = ""
            consumeUnseenForCurrentView()
        }
    }

    // MARK: - Left Master Sidebar (공용 + 사용한 앱)

    private func combinedCount(for scopeKey: String) -> Int {
        let vocabCount = coordinator.recognitionVocab.filter { $0.scopeKey == scopeKey }.count
        let lexCount = coordinator.snapshot.lexicon.filter { entry in
            entry.source != .builtinSeed && (scopeKey == RecognitionVocabEntry.globalScopeKey ? entry.appScope == nil : entry.appScope == scopeKey)
        }.count
        return vocabCount + lexCount
    }

    private var masterSidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                masterRow(
                    title: coordinator.t("공용", "Global", ja: "共通", zh: "全局"),
                    subtitle: coordinator.t("모든 앱 기본", "All apps default", ja: "全アプリ共通", zh: "所有应用默认"),
                    count: combinedCount(for: RecognitionVocabEntry.globalScopeKey),
                    isSelected: selection == .global,
                    hasNew: coordinator.hasUnseenPersonalization(scopeKey: RecognitionVocabEntry.globalScopeKey)
                ) {
                    Image(systemName: "globe")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(selection == .global ? IdiolectTheme.textPrimary : IdiolectTheme.textSecondary)
                        .frame(width: 24, height: 24)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(IdiolectTheme.surfaceElevated))
                } onTap: {
                    selection = .global
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 12)
            .padding(.bottom, 10)

            HStack {
                Text(coordinator.t("사용한 앱", "Apps", ja: "使用したアプリ", zh: "已用应用"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(IdiolectTheme.textMuted)
                Spacer()
                Button {
                    showAddAppPopover.toggle()
                } label: {
                    HStack(spacing: 2) {
                        Image(systemName: "plus")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text(coordinator.t("추가", "Add", ja: "追加", zh: "添加"))
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .foregroundStyle(IdiolectTheme.textSecondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(IdiolectTheme.surfaceElevated))
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showAddAppPopover, arrowEdge: .trailing) {
                    addAppPopoverContent
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 6)

            ScrollView {
                LazyVStack(spacing: 3) {
                    if coordinator.snapshot.appOverrides.isEmpty {
                        Text(coordinator.t(
                            "다른 앱에서 말하면\n자동으로 이곳에 추가됩니다.",
                            "Dictate in any app and it will\nappear here automatically.",
                            ja: "他のアプリで話すと\n自動でここに追加されます。",
                            zh: "在其他应用中说话后\n会自动添加到这里。"
                        ))
                            .font(.system(size: 11.5))
                            .foregroundStyle(IdiolectTheme.textMuted)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 24)
                            .padding(.horizontal, 12)
                    } else {
                        ForEach(coordinator.snapshot.appOverrides) { app in
                            masterRow(
                                title: app.appName,
                                subtitle: app.useCustomStyle ? "전용 스타일" : app.category.displayName,
                                count: combinedCount(for: app.bundleId),
                                isSelected: selection == .app(app.bundleId),
                                hasNew: coordinator.hasUnseenPersonalization(scopeKey: app.bundleId)
                            ) {
                                appIconView(bundleId: app.bundleId, fallbackCategory: app.category, size: 24)
                            } onTap: {
                                selection = .app(app.bundleId)
                            }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 16)
            }
        }
        .background(IdiolectTheme.surfaceSidebar.opacity(0.45))
    }

    private var addAppPopoverContent: some View {
        let candidates = coordinator.runningCandidateApps()
        return VStack(alignment: .leading, spacing: 8) {
            Text(coordinator.t("실행 중인 앱 추가", "Add Running App", ja: "起動中のアプリを追加", zh: "添加运行中的应用"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(IdiolectTheme.textPrimary)

            if candidates.isEmpty {
                Text(coordinator.t(
                    "추가할 수 있는 실행 중인 앱이 없습니다.",
                    "No eligible running apps found.",
                    ja: "追加できる起動中アプリがありません。",
                    zh: "没有可添加的运行中应用。"
                ))
                    .font(.system(size: 11.5))
                    .foregroundStyle(IdiolectTheme.textMuted)
                    .padding(.vertical, 8)
            } else {
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(candidates, id: \.bundleId) { app in
                            Button {
                                coordinator.registerManualAppOverride(bundleId: app.bundleId, appName: app.appName)
                                selection = .app(app.bundleId)
                                showAddAppPopover = false
                            } label: {
                                HStack(spacing: 8) {
                                    appIconView(bundleId: app.bundleId, fallbackCategory: .general, size: 20)
                                    Text(app.appName)
                                        .font(.system(size: 12))
                                        .foregroundStyle(IdiolectTheme.textPrimary)
                                        .lineLimit(1)
                                    Spacer()
                                    Image(systemName: "plus.circle")
                                        .font(.system(size: 11))
                                        .foregroundStyle(IdiolectTheme.textMuted)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(IdiolectTheme.surfaceElevated))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 220)
            }
        }
        .padding(14)
        .frame(width: 240)
    }

    private func masterRow<Icon: View>(
        title: String,
        subtitle: String,
        count: Int,
        isSelected: Bool,
        hasNew: Bool,
        @ViewBuilder icon: () -> Icon,
        onTap: @escaping () -> Void
    ) -> some View {
        Button(action: onTap) {
            HStack(spacing: 9) {
                icon()
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(title)
                            .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(IdiolectTheme.textPrimary)
                            .lineLimit(1)
                        if hasNew {
                            Circle()
                                .fill(IdiolectTheme.statusEmerald)
                                .frame(width: 6, height: 6)
                        }
                    }
                    Text(subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(IdiolectTheme.textMuted)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                if count > 0 {
                    Text("\(count)")
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(IdiolectTheme.textMuted)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(IdiolectTheme.surfaceElevated))
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? IdiolectTheme.surfaceElevated : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(isSelected ? IdiolectTheme.borderHairline : Color.clear, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Right Detail Pane

    @ViewBuilder
    private var detailPane: some View {
        switch selection {
        case .global:
            unifiedDetailContent(
                title: coordinator.t("공용 단어", "Global Words", ja: "共通単語", zh: "全局词库"),
                subtitle: coordinator.t(
                    "모든 앱에서 공통으로 적용되는 내 단어와 표현입니다.",
                    "Your personal words and replacements applied across all apps.",
                    ja: "すべてのアプリで共通に適用される単語と表現です。",
                    zh: "在所有应用中通用生效的个人词汇与替换规则。"
                ),
                scopeKey: RecognitionVocabEntry.globalScopeKey,
                scopeAppName: coordinator.t("공용", "Global", ja: "共通", zh: "全局"),
                lexiconScope: nil,
                appOverride: nil
            )
        case .app(let bundleId):
            if let app = coordinator.snapshot.appOverrides.first(where: { $0.bundleId == bundleId }) {
                unifiedDetailContent(
                    title: app.appName,
                    subtitle: coordinator.t(
                        "이 앱에서 자주 쓰는 단어와 전용 문체 설정입니다.",
                        "App-specific vocabulary and writing tone for this app.",
                        ja: "このアプリでよく使う単語と専用スタイル設定です。",
                        zh: "该应用专属的常用词汇与文风设置。"
                    ),
                    scopeKey: app.bundleId,
                    scopeAppName: app.appName,
                    lexiconScope: app.bundleId,
                    appOverride: app
                )
            } else {
                VStack(spacing: 10) {
                    Text(coordinator.t("앱을 찾을 수 없습니다.", "App not found.", ja: "アプリが見つかりません。", zh: "未找到该应用。"))
                        .font(.system(size: 13))
                        .foregroundStyle(IdiolectTheme.textMuted)
                    IdiolectSecondaryButton(title: coordinator.t("공용으로 돌아가기", "Back to Global", ja: "共通に戻る", zh: "返回全局")) {
                        selection = .global
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func unifiedDetailContent(
        title: String,
        subtitle: String,
        scopeKey: String,
        scopeAppName: String,
        lexiconScope: String?,
        appOverride: AppStyleOverride?
    ) -> some View {
        let vocabEntries = coordinator.recognitionVocab.filter { $0.scopeKey == scopeKey }
        let lexiconEntries = coordinator.snapshot.lexicon.filter { entry in
            let scopeMatch = (lexiconScope == nil) ? (entry.appScope == nil) : (entry.appScope == lexiconScope)
            guard scopeMatch else { return false }
            if entry.source == .builtinSeed && !showBuiltinSeeds {
                return false
            }
            return true
        }

        let combined: [UnifiedWordItem] = {
            var list: [UnifiedWordItem] = vocabEntries.map { .vocab($0) } + lexiconEntries.map { .correction($0) }
            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !q.isEmpty {
                list = list.filter { $0.searchBlob.contains(q) }
            }
            if sortMode == .alphabetical {
                list.sort { $0.primaryText.localizedCaseInsensitiveCompare($1.primaryText) == .orderedAscending }
            }
            return list
        }()

        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Header
                HStack(spacing: 12) {
                    if let app = appOverride {
                        appIconView(bundleId: app.bundleId, fallbackCategory: app.category, size: 32)
                    } else {
                        Image(systemName: "globe")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(IdiolectTheme.textPrimary)
                            .frame(width: 32, height: 32)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(IdiolectTheme.surfaceElevated))
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(IdiolectTheme.textPrimary)
                        Text(subtitle)
                            .font(.system(size: 12))
                            .foregroundStyle(IdiolectTheme.textSecondary)
                    }
                    Spacer()
                    if let app = appOverride {
                        Button {
                            coordinator.deleteAppOverride(bundleId: app.bundleId)
                            selection = .global
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 12))
                                .foregroundStyle(IdiolectTheme.textMuted)
                        }
                        .buttonStyle(.plain)
                        .help("앱 목록에서 제거")
                    }
                }

                // Inline Per-App Style Strip (apps only)
                if let app = appOverride {
                    appStyleStrip(app)
                }

                // Unified "+ 단어 추가" Bar
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        IdiolectTextField(
                            placeholder: "기억할 단어 (예: Supabase, 앱별)",
                            text: $newWord
                        ) {
                            commitUnifiedWord(scopeKey: scopeKey, appName: scopeAppName, lexiconScope: lexiconScope)
                        }

                        IdiolectTextField(
                            placeholder: "잘못 들리는 말 · 선택 (예: 애별)",
                            text: $newMisheard
                        ) {
                            commitUnifiedWord(scopeKey: scopeKey, appName: scopeAppName, lexiconScope: lexiconScope)
                        }
                        .frame(maxWidth: 210)

                        IdiolectPrimaryButton(title: "추가") {
                            commitUnifiedWord(scopeKey: scopeKey, appName: scopeAppName, lexiconScope: lexiconScope)
                        }
                    }

                    // Search + Sort + Optional Builtin Toggle
                    HStack(spacing: 8) {
                        IdiolectTextField(placeholder: "단어 검색...", text: $searchText)
                            .frame(width: 190)

                        Spacer()

                        if lexiconScope == nil {
                            Toggle(isOn: $showBuiltinSeeds) {
                                Text("기본 사전 포함")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(IdiolectTheme.textMuted)
                            }
                            .toggleStyle(.checkbox)
                        }

                        Picker("", selection: $sortMode) {
                            ForEach(SortMode.allCases, id: \.self) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 128)
                    }
                }
                .obsidianCard(cornerRadius: 11, padding: 14)

                // Unified Word List
                if combined.isEmpty {
                    VStack(spacing: 6) {
                        Text(searchText.isEmpty ? "아직 등록된 단어가 없어요" : "검색 결과가 없어요")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(IdiolectTheme.textSecondary)
                        if searchText.isEmpty {
                            Text("위에서 직접 추가하거나 평소처럼 말하고 오타를 고치면 자동으로 채워집니다.")
                                .font(.system(size: 12))
                                .foregroundStyle(IdiolectTheme.textMuted)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 36)
                    .obsidianCard(cornerRadius: 11, padding: 16)
                } else {
                    LazyVStack(spacing: 6) {
                        ForEach(combined) { item in
                            switch item {
                            case .vocab(let entry):
                                vocabRow(entry, isAppScoped: lexiconScope != nil)
                            case .correction(let entry):
                                correctionRow(entry, isAppScoped: lexiconScope != nil)
                            }
                        }
                    }
                }

                // Compact Global Custom Fillers (공용 하단에만 깔끔하게)
                if lexiconScope == nil {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("제거할 습관어")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(IdiolectTheme.textPrimary)
                            Spacer()
                            HStack(spacing: 6) {
                                IdiolectTextField(placeholder: "예: 그니까, 약간", text: $newFiller) {
                                    addFiller()
                                }
                                .frame(width: 160)
                                IdiolectSecondaryButton(title: "추가") {
                                    addFiller()
                                }
                            }
                        }

                        if !coordinator.snapshot.customFillers.isEmpty {
                            FlowLayout(spacing: 6) {
                                ForEach(coordinator.snapshot.customFillers, id: \.self) { phrase in
                                    HStack(spacing: 5) {
                                        Text(phrase)
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(IdiolectTheme.textPrimary)
                                        Button {
                                            coordinator.removeFiller(phrase)
                                        } label: {
                                            Image(systemName: "xmark")
                                                .font(.system(size: 8.5, weight: .bold))
                                                .foregroundStyle(IdiolectTheme.textMuted)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(IdiolectTheme.surfaceElevated))
                                }
                            }
                        }
                    }
                    .obsidianCard(cornerRadius: 11, padding: 14)
                    .padding(.top, 4)
                }
            }
            .padding(24)
        }
    }

    // MARK: - Unified Rows

    private func vocabRow(_ entry: RecognitionVocabEntry, isAppScoped: Bool) -> some View {
        let isNew = highlightedVocabIds.contains(entry.id) || coordinator.unseenVocabIds.contains(entry.id)
        return HStack(spacing: 10) {
            if editingVocabId == entry.id {
                IdiolectTextField(placeholder: "단어 입력", text: $editingVocabText) {
                    saveEditedVocab(entry)
                }
                IdiolectPrimaryButton(title: "저장") {
                    saveEditedVocab(entry)
                }
                IdiolectSecondaryButton(title: "취소") {
                    editingVocabId = nil
                }
            } else {
                Text(entry.term)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(IdiolectTheme.textPrimary)

                if isNew {
                    newPill
                }

                Text(entry.isAutoLearned ? "자동" : "직접")
                    .font(.system(size: 10.5))
                    .foregroundStyle(IdiolectTheme.textMuted)

                Spacer()

                if isAppScoped {
                    Button {
                        coordinator.updateRecognitionVocab(
                            id: entry.id,
                            newTerm: entry.term,
                            newScopeKey: RecognitionVocabEntry.globalScopeKey,
                            newAppName: "공용"
                        )
                    } label: {
                        Image(systemName: "globe")
                            .font(.system(size: 11.5))
                            .foregroundStyle(IdiolectTheme.textMuted)
                            .padding(5)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("공용으로 이동")
                }

                Button {
                    editingVocabId = entry.id
                    editingVocabText = entry.term
                } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 11.5))
                        .foregroundStyle(IdiolectTheme.textMuted)
                        .padding(5)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("수정")

                Button {
                    coordinator.removeRecognitionVocab(id: entry.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11.5))
                        .foregroundStyle(IdiolectTheme.textMuted)
                        .padding(5)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("삭제")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(IdiolectTheme.surfaceCard)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(isNew ? IdiolectTheme.statusEmerald.opacity(0.45) : IdiolectTheme.borderHairline, lineWidth: 1)
        )
    }

    private func correctionRow(_ entry: LexiconEntry, isAppScoped: Bool) -> some View {
        let isNew = highlightedLexiconIds.contains(entry.id) || coordinator.unseenLexiconIds.contains(entry.id)
        let targetWord = entry.preference == .hangul ? entry.hangulForm : entry.englishForm
        let spokenDisplay = (entry.spokenForms.first ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let showArrow = !spokenDisplay.isEmpty && spokenDisplay.caseInsensitiveCompare(targetWord) != .orderedSame

        return HStack(spacing: 8) {
            if showArrow {
                Text(spokenDisplay)
                    .font(.system(size: 12.5))
                    .foregroundStyle(IdiolectTheme.textMuted)
                Image(systemName: "arrow.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(IdiolectTheme.textMuted)
            }

            Text(targetWord)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(IdiolectTheme.textPrimary)

            if isNew {
                newPill
            }

            Text(entry.source == .builtinSeed ? "기본" : "교정")
                .font(.system(size: 10.5))
                .foregroundStyle(IdiolectTheme.textMuted)

            Spacer()

            if isAppScoped {
                Button {
                    coordinator.promoteLexiconToGlobal(id: entry.id)
                } label: {
                    Image(systemName: "globe")
                        .font(.system(size: 11.5))
                        .foregroundStyle(IdiolectTheme.textMuted)
                        .padding(5)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("공용으로 이동")
            }

            Button {
                coordinator.deleteLexicon(id: entry.id)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 11.5))
                    .foregroundStyle(IdiolectTheme.textMuted)
                    .padding(5)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("삭제")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(IdiolectTheme.surfaceCard)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(isNew ? IdiolectTheme.statusEmerald.opacity(0.45) : IdiolectTheme.borderHairline, lineWidth: 1)
        )
    }

    private var newPill: some View {
        Text("NEW")
            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
            .foregroundStyle(IdiolectTheme.statusEmerald)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(IdiolectTheme.statusEmerald.opacity(0.14)))
    }

    // MARK: - Per-App Style Strip

    private func appStyleStrip(_ item: AppStyleOverride) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: Binding(
                get: { item.useCustomStyle },
                set: { enabled in
                    var updated = item
                    updated.useCustomStyle = enabled
                    if enabled, let base = coordinator.snapshot.profiles.first(where: { $0.category == item.category }) {
                        updated.preferEnglishTechTerms = base.preferEnglishTechTerms
                        updated.smartPunctuation = base.smartPunctuation
                        updated.appendPeriod = base.appendPeriod
                    }
                    coordinator.saveAppOverride(updated)
                }
            )) {
                Text("이 앱 전용 문체 설정")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(IdiolectTheme.textPrimary)
            }
            .toggleStyle(.switch)

            if item.useCustomStyle {
                HStack(spacing: 16) {
                    Toggle("기술 용어 영문 우선", isOn: Binding(
                        get: { item.preferEnglishTechTerms },
                        set: { val in
                            var updated = item
                            updated.preferEnglishTechTerms = val
                            coordinator.saveAppOverride(updated)
                        }
                    ))
                    .toggleStyle(.checkbox)

                    Toggle("문장부호 복원", isOn: Binding(
                        get: { item.smartPunctuation },
                        set: { val in
                            var updated = item
                            updated.smartPunctuation = val
                            coordinator.saveAppOverride(updated)
                        }
                    ))
                    .toggleStyle(.checkbox)

                    Toggle("마침표 자동 추가", isOn: Binding(
                        get: { item.appendPeriod },
                        set: { val in
                            var updated = item
                            updated.appendPeriod = val
                            coordinator.saveAppOverride(updated)
                        }
                    ))
                    .toggleStyle(.checkbox)

                    Spacer()
                }
                .font(.system(size: 12))
                .foregroundStyle(IdiolectTheme.textSecondary)
            }
        }
        .obsidianCard(cornerRadius: 11, padding: 14)
    }

    // MARK: - Actions

    private func commitUnifiedWord(scopeKey: String, appName: String, lexiconScope: String?) {
        let word = newWord.trimmingCharacters(in: .whitespacesAndNewlines)
        let misheard = newMisheard.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !word.isEmpty else { return }

        if misheard.isEmpty {
            coordinator.addRecognitionVocab(rawInput: word, scopeKey: scopeKey, appName: appName)
        } else {
            // Register deterministic correction AND also hint the target word to MLX vocab
            let hasLatin = word.unicodeScalars.contains { ($0.value >= 65 && $0.value <= 90) || ($0.value >= 97 && $0.value <= 122) }
            coordinator.addLexiconEntry(
                spoken: misheard,
                english: word,
                hangul: word,
                preference: hasLatin ? .english : .hangul,
                scope: lexiconScope
            )
            coordinator.addRecognitionVocab(rawInput: word, scopeKey: scopeKey, appName: appName)
        }
        newWord = ""
        newMisheard = ""
    }

    private func saveEditedVocab(_ entry: RecognitionVocabEntry) {
        let trimmed = editingVocabText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        coordinator.updateRecognitionVocab(
            id: entry.id,
            newTerm: trimmed,
            newScopeKey: entry.scopeKey,
            newAppName: entry.appName
        )
        editingVocabId = nil
    }

    private func addFiller() {
        let trimmed = newFiller.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        coordinator.addFiller(trimmed)
        newFiller = ""
    }

    @ViewBuilder
    private func appIconView(bundleId: String, fallbackCategory: AppCategory, size: CGFloat = 28) -> some View {
        if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: appURL.path))
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
        } else {
            Image(systemName: fallbackCategory.symbolName)
                .font(.system(size: size * 0.55))
                .foregroundStyle(IdiolectTheme.textSecondary)
                .frame(width: size, height: size)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(IdiolectTheme.surfaceInput))
        }
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        let maxW = proposal.width ?? 600
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowH: CGFloat = 0
        for sub in subviews {
            let sz = sub.sizeThatFits(.unspecified)
            if x + sz.width > maxW && x > 0 {
                x = 0
                y += rowH + spacing
                rowH = 0
            }
            x += sz.width + spacing
            rowH = max(rowH, sz.height)
        }
        return CGSize(width: maxW, height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowH: CGFloat = 0
        for sub in subviews {
            let sz = sub.sizeThatFits(.unspecified)
            if x + sz.width > bounds.maxX && x > bounds.minX {
                x = bounds.minX
                y += rowH + spacing
                rowH = 0
            }
            sub.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sz))
            x += sz.width + spacing
            rowH = max(rowH, sz.height)
        }
    }
}
