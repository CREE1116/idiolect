import AppKit
import SwiftUI

struct PersonalizationView: View {
    @Bindable var coordinator: DictationCoordinator

    // Master-detail state
    @State private var selectedTarget: SettingsTarget = .common
    @State private var detailTab: DetailTab = .vocab
    @State private var highlightedVocabIds: Set<UUID> = []
    @State private var highlightedLexiconIds: Set<Int64> = []

    // Vocab dictionary state
    @State private var vocabSearchText: String = ""
    @State private var newVocabInput: String = ""
    @State private var editingVocabId: UUID? = nil
    @State private var editingVocabText: String = ""

    // Replacement lexicon state
    @State private var lexiconSearchText = ""
    @State private var newSpoken = ""
    @State private var newEnglish = ""
    @State private var newHangul = ""
    @State private var newPref: ScriptPreference = .english
    @State private var newFiller = ""

    enum SettingsTarget: Hashable {
        case common
        case app(String) // bundleId
    }

    enum DetailTab: String, CaseIterable, Identifiable {
        case vocab = "어휘 사전"
        case lexicon = "치환 단어장"
        var id: String { rawValue }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            IdiolectSectionHeader(
                "개인화",
                subtitle: "자주 말하는 어휘는 어휘 사전에, 글을 고친 교정은 치환 단어장에 자동으로 쌓입니다."
            )
            .padding(.horizontal, 32)
            .padding(.top, 32)

            HStack(alignment: .top, spacing: 14) {
                leftMasterList
                rightDetailPane
            }
            .padding(.horizontal, 32)
            .padding(.bottom, 24)
        }
        .onAppear {
            markCurrentViewSeen()
        }
        .onChange(of: selectedTarget) { _, _ in
            markCurrentViewSeen()
        }
        .onChange(of: detailTab) { _, _ in
            markCurrentViewSeen()
        }
    }

    private var activeScopeKey: String {
        switch selectedTarget {
        case .common: return RecognitionVocabEntry.globalScopeKey
        case .app(let bundleId): return bundleId
        }
    }

    private func markCurrentViewSeen() {
        switch detailTab {
        case .vocab:
            highlightedVocabIds = coordinator.consumeUnseenVocab(scopeKey: activeScopeKey)
            highlightedLexiconIds = []
        case .lexicon:
            highlightedLexiconIds = coordinator.consumeUnseenLexicon(scopeKey: activeScopeKey)
            highlightedVocabIds = []
        }
    }

    private func detailTabLabel(_ tab: DetailTab, scopeKey: String) -> String {
        switch tab {
        case .vocab:
            return coordinator.hasUnseenVocab(scopeKey: scopeKey) ? "어휘 사전 · NEW" : tab.rawValue
        case .lexicon:
            return coordinator.hasUnseenLexicon(scopeKey: scopeKey) ? "치환 단어장 · NEW" : tab.rawValue
        }
    }

    private var newPillBadge: some View {
        Text("NEW")
            .font(.system(size: 8.5, weight: .bold, design: .monospaced))
            .foregroundStyle(IdiolectTheme.primaryButtonFg)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(Capsule().fill(IdiolectTheme.statusEmerald))
    }

    // MARK: - Left Master List (공용 + 사용한 앱)

    private var leftMasterList: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                masterRow(
                    title: "공용",
                    subtitle: "모든 앱 공통",
                    count: coordinator.recognitionVocab.filter(\.isGlobal).count,
                    isSelected: selectedTarget == .common,
                    hasCustomDot: false,
                    hasNew: coordinator.hasUnseenPersonalization(scopeKey: RecognitionVocabEntry.globalScopeKey)
                ) {
                    Image(systemName: "globe")
                        .font(.system(size: 13))
                        .foregroundStyle(IdiolectTheme.textSecondary)
                        .frame(width: 20, height: 20)
                } action: {
                    selectTarget(.common)
                }
            }
            .padding(8)

            Divider().overlay(IdiolectTheme.borderHairline)

            HStack {
                Text("사용한 앱")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(IdiolectTheme.textMuted)
                Spacer()

                let candidates = coordinator.runningCandidateApps()
                Menu {
                    if candidates.isEmpty {
                        Text("추가할 수 있는 실행 중인 앱이 없습니다")
                    } else {
                        ForEach(candidates, id: \.bundleId) { app in
                            Button(app.appName) {
                                coordinator.registerManualAppOverride(bundleId: app.bundleId, appName: app.appName)
                                selectTarget(.app(app.bundleId))
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "plus")
                            .font(.system(size: 10, weight: .semibold))
                        Text("추가")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .foregroundStyle(IdiolectTheme.textSecondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .contentShape(Rectangle())
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(IdiolectTheme.surfaceInput)
                    )
                }
                .menuStyle(.borderlessButton)
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 6)

            ScrollView {
                VStack(alignment: .leading, spacing: 3) {
                    if coordinator.snapshot.appOverrides.isEmpty {
                        Text("외부 앱에서 받아쓰기를 사용하면 자동으로 여기에 추가됩니다.")
                            .font(.system(size: 11))
                            .foregroundStyle(IdiolectTheme.textMuted)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 12)
                    } else {
                        ForEach(coordinator.snapshot.appOverrides) { app in
                            let count = coordinator.recognitionVocab.filter { $0.scopeKey == app.bundleId }.count
                            masterRow(
                                title: app.appName,
                                subtitle: app.useCount > 0 ? "\(app.useCount)회 사용" : app.category.displayName,
                                count: count,
                                isSelected: selectedTarget == .app(app.bundleId),
                                hasCustomDot: app.useCustomStyle,
                                hasNew: coordinator.hasUnseenPersonalization(scopeKey: app.bundleId)
                            ) {
                                appIconView(bundleId: app.bundleId, fallbackCategory: app.category, size: 20)
                            } action: {
                                selectTarget(.app(app.bundleId))
                            }
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
            }
        }
        .frame(width: 205)
        .frame(maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(IdiolectTheme.surfaceCard)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(IdiolectTheme.borderHairline, lineWidth: 1)
                )
        )
    }

    private func selectTarget(_ target: SettingsTarget) {
        selectedTarget = target
        vocabSearchText = ""
        newVocabInput = ""
        editingVocabId = nil
        lexiconSearchText = ""
    }

    @ViewBuilder
    private func masterRow<Icon: View>(
        title: String,
        subtitle: String,
        count: Int?,
        isSelected: Bool,
        hasCustomDot: Bool,
        hasNew: Bool,
        @ViewBuilder icon: () -> Icon,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                icon()
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(title)
                            .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(isSelected ? IdiolectTheme.textPrimary : IdiolectTheme.textSecondary)
                            .lineLimit(1)
                        if hasCustomDot {
                            Circle()
                                .fill(IdiolectTheme.statusEmerald)
                                .frame(width: 5, height: 5)
                        }
                    }
                    Text(subtitle)
                        .font(.system(size: 10))
                        .foregroundStyle(IdiolectTheme.textMuted)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                if hasNew {
                    newPillBadge
                } else if let count, count > 0 {
                    Text("\(count)")
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(isSelected ? IdiolectTheme.textPrimary : IdiolectTheme.textMuted)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            Capsule().fill(isSelected ? IdiolectTheme.selectionFill : IdiolectTheme.surfaceInput)
                        )
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isSelected ? IdiolectTheme.selectionFill : Color.clear)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Right Detail Pane

    @ViewBuilder
    private var rightDetailPane: some View {
        switch selectedTarget {
        case .common:
            commonDetailView
        case .app(let bundleId):
            if let app = coordinator.snapshot.appOverrides.first(where: { $0.bundleId == bundleId }) {
                appDetailView(app)
            } else {
                commonDetailView
            }
        }
    }

    private var commonDetailView: some View {
        let vocabEntries = coordinator.recognitionVocab.filter(\.isGlobal)
        let lexiconEntries = coordinator.snapshot.lexicon.filter { $0.appScope == nil }

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "globe")
                    .font(.system(size: 16))
                    .foregroundStyle(IdiolectTheme.textSecondary)
                    .frame(width: 30, height: 30)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(IdiolectTheme.surfaceInput))

                VStack(alignment: .leading, spacing: 2) {
                    Text("공용")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(IdiolectTheme.textPrimary)
                    Text("모든 앱에 공통으로 적용되는 어휘 사전과 치환 단어장입니다.")
                        .font(.system(size: 11))
                        .foregroundStyle(IdiolectTheme.textMuted)
                }

                Spacer()

                IdiolectSegmentedControl(
                    options: DetailTab.allCases,
                    selection: $detailTab,
                    label: { detailTabLabel($0, scopeKey: RecognitionVocabEntry.globalScopeKey) }
                )
            }
            .obsidianCard(cornerRadius: 10, padding: 14)

            switch detailTab {
            case .vocab:
                dictionaryCard(
                    entries: vocabEntries,
                    scopeKey: RecognitionVocabEntry.globalScopeKey,
                    appName: "공통",
                    allowPromoteToGlobal: false,
                    emptyMessage: "아직 등록된 공용 어휘가 없습니다. 직접 추가하거나 여러 앱의 어휘 사전에서 공통으로 유의미하게 반복되는 단어가 공용으로 승격됩니다."
                )
            case .lexicon:
                lexiconCard(entries: lexiconEntries, scope: nil, showGlobalExtras: true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func appDetailView(_ item: AppStyleOverride) -> some View {
        let vocabEntries = coordinator.recognitionVocab.filter { $0.scopeKey == item.bundleId }
        let lexiconEntries = coordinator.snapshot.lexicon.filter {
            $0.appScope == item.bundleId || $0.appScope == item.category.rawValue
        }

        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    appIconView(bundleId: item.bundleId, fallbackCategory: item.category, size: 30)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(item.appName)
                                .font(.system(size: 14.5, weight: .semibold))
                                .foregroundStyle(IdiolectTheme.textPrimary)
                            if item.useCount > 0 {
                                Text("\(item.useCount)회")
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(IdiolectTheme.textMuted)
                            }
                        }
                        Text("공용 항목과 함께 이 앱 전용 어휘·치환 규칙이 적용됩니다.")
                            .font(.system(size: 11))
                            .foregroundStyle(IdiolectTheme.textMuted)
                    }

                    Spacer()

                    IdiolectSegmentedControl(
                        options: DetailTab.allCases,
                        selection: $detailTab,
                        label: { detailTabLabel($0, scopeKey: item.bundleId) }
                    )

                    Button {
                        coordinator.deleteAppOverride(bundleId: item.bundleId)
                        selectTarget(.common)
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 11.5))
                            .foregroundStyle(IdiolectTheme.textMuted)
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("목록에서 앱 제거")
                }

                Divider().overlay(IdiolectTheme.borderHairline)

                HStack(spacing: 12) {
                    Toggle("전용 스타일", isOn: Binding(
                        get: { item.useCustomStyle },
                        set: { enabled in
                            var updated = item
                            updated.useCustomStyle = enabled
                            if enabled, let base = coordinator.snapshot.profiles.first(where: { $0.category == item.category }) {
                                updated.preferEnglishTechTerms = base.preferEnglishTechTerms
                                updated.appendPeriod = base.appendPeriod
                                updated.smartPunctuation = base.smartPunctuation
                                updated.endingTone = base.endingTone
                            }
                            coordinator.saveAppOverride(updated)
                        }
                    ))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(IdiolectTheme.textPrimary)

                    if item.useCustomStyle {
                        Toggle("영문 용어", isOn: Binding(
                            get: { item.preferEnglishTechTerms },
                            set: { val in
                                var updated = item
                                updated.preferEnglishTechTerms = val
                                coordinator.saveAppOverride(updated)
                            }
                        ))
                        .font(.system(size: 11.5))
                        .foregroundStyle(IdiolectTheme.textSecondary)

                        Toggle("문장부호", isOn: Binding(
                            get: { item.smartPunctuation },
                            set: { val in
                                var updated = item
                                updated.smartPunctuation = val
                                coordinator.saveAppOverride(updated)
                            }
                        ))
                        .font(.system(size: 11.5))
                        .foregroundStyle(IdiolectTheme.textSecondary)

                        Toggle("마침표", isOn: Binding(
                            get: { item.appendPeriod },
                            set: { val in
                                var updated = item
                                updated.appendPeriod = val
                                coordinator.saveAppOverride(updated)
                            }
                        ))
                        .font(.system(size: 11.5))
                        .foregroundStyle(IdiolectTheme.textSecondary)

                        Spacer()

                        IdiolectMenuPicker(
                            selection: Binding(
                                get: { item.endingTone },
                                set: { val in
                                    var updated = item
                                    updated.endingTone = val
                                    coordinator.saveAppOverride(updated)
                                }
                            ),
                            title: item.endingTone.label,
                            options: EndingTone.allCases.map { ($0, $0.label) }
                        )
                        .frame(width: 108)
                    } else {
                        Spacer()
                    }
                }
            }
            .obsidianCard(cornerRadius: 10, padding: 14)

            switch detailTab {
            case .vocab:
                dictionaryCard(
                    entries: vocabEntries,
                    scopeKey: item.bundleId,
                    appName: item.appName,
                    allowPromoteToGlobal: true,
                    emptyMessage: "\(item.appName)에서 통계적으로 유의미하게 반복되는 단어가 자동으로 쌓이며, 위에서 직접 추가할 수도 있습니다."
                )
            case .lexicon:
                lexiconCard(entries: lexiconEntries, scope: item.bundleId, showGlobalExtras: false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - Dictionary View (어휘 사전)

    private func dictionaryCard(
        entries: [RecognitionVocabEntry],
        scopeKey: String,
        appName: String,
        allowPromoteToGlobal: Bool,
        emptyMessage: String
    ) -> some View {
        let q = vocabSearchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = entries
            .filter { q.isEmpty || $0.term.lowercased().contains(q) }
            .sorted { a, b in
                if a.isAutoLearned != b.isAutoLearned { return !a.isAutoLearned }
                if a.useCount != b.useCount { return a.useCount > b.useCount }
                return a.term.localizedCaseInsensitiveCompare(b.term) == .orderedAscending
            }

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                IdiolectTextField(placeholder: "어휘 검색...", text: $vocabSearchText)
                    .frame(width: 160)

                IdiolectTextField(placeholder: "단어 추가 (예: Idiolect, Supabase)", text: $newVocabInput) {
                    commitVocab(scopeKey: scopeKey, appName: appName)
                }

                IdiolectPrimaryButton(title: "추가") {
                    commitVocab(scopeKey: scopeKey, appName: appName)
                }
            }

            Divider().overlay(IdiolectTheme.borderHairline)

            if entries.isEmpty {
                VStack(spacing: 6) {
                    Text("등록된 어휘가 없습니다")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(IdiolectTheme.textPrimary)
                    Text(emptyMessage)
                        .font(.system(size: 11.5))
                        .foregroundStyle(IdiolectTheme.textMuted)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.vertical, 36)
            } else if filtered.isEmpty {
                Text("'\(vocabSearchText)'와 일치하는 어휘가 없습니다.")
                    .font(.system(size: 12))
                    .foregroundStyle(IdiolectTheme.textMuted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.vertical, 32)
            } else {
                HStack {
                    Text("어휘 (\(filtered.count))")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(IdiolectTheme.textMuted)
                    Spacer()
                    Text("출처 · 사용")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(IdiolectTheme.textMuted)
                        .padding(.trailing, allowPromoteToGlobal ? 96 : 54)
                }
                .padding(.horizontal, 6)

                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(filtered) { entry in
                            dictionaryRow(entry: entry, allowPromoteToGlobal: allowPromoteToGlobal)
                            Divider().overlay(IdiolectTheme.borderHairline.opacity(0.6))
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .obsidianCard(cornerRadius: 10, padding: 14)
    }

    @ViewBuilder
    private func dictionaryRow(entry: RecognitionVocabEntry, allowPromoteToGlobal: Bool) -> some View {
        let isEditing = (editingVocabId == entry.id)

        HStack(spacing: 10) {
            if isEditing {
                IdiolectTextField(placeholder: "어휘 수정", text: $editingVocabText) {
                    saveEditedVocab(entry)
                }
                IdiolectPrimaryButton(title: "저장") {
                    saveEditedVocab(entry)
                }
                IdiolectGhostButton(title: "취소") {
                    editingVocabId = nil
                }
            } else {
                HStack(spacing: 6) {
                    Text(entry.term)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(IdiolectTheme.textPrimary)
                        .lineLimit(1)
                    if highlightedVocabIds.contains(entry.id) || coordinator.unseenVocabIds.contains(entry.id) {
                        newPillBadge
                    }
                }

                Spacer()

                HStack(spacing: 6) {
                    Text(entry.isAutoLearned ? "자동" : "직접")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(entry.isAutoLearned ? IdiolectTheme.textMuted : IdiolectTheme.textSecondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(IdiolectTheme.surfaceInput))

                    Text("\(entry.useCount)회")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(IdiolectTheme.textMuted)
                        .frame(width: 34, alignment: .trailing)
                }

                if allowPromoteToGlobal {
                    Button {
                        coordinator.updateRecognitionVocab(
                            id: entry.id,
                            newTerm: entry.term,
                            newScopeKey: RecognitionVocabEntry.globalScopeKey,
                            newAppName: "공통"
                        )
                    } label: {
                        Text("공용")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(IdiolectTheme.textSecondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(IdiolectTheme.surfaceInput)
                            )
                    }
                    .buttonStyle(.plain)
                    .help("공용 어휘 사전으로 이동")
                }

                Button {
                    editingVocabId = entry.id
                    editingVocabText = entry.term
                } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 11))
                        .foregroundStyle(IdiolectTheme.textMuted)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("수정")

                Button {
                    if editingVocabId == entry.id { editingVocabId = nil }
                    coordinator.removeRecognitionVocab(id: entry.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                        .foregroundStyle(IdiolectTheme.textMuted)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("삭제")
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 7)
    }

    // MARK: - Replacement Lexicon View (치환 단어장)

    private func lexiconCard(entries: [LexiconEntry], scope: String?, showGlobalExtras: Bool) -> some View {
        let q = lexiconSearchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = q.isEmpty
            ? entries
            : entries.filter { entry in
                entry.englishForm.lowercased().contains(q)
                    || entry.hangulForm.lowercased().contains(q)
                    || entry.spokenForms.contains(where: { $0.lowercased().contains(q) })
            }
        let autoEvents = showGlobalExtras
            ? coordinator.snapshot.learningEvents.filter { $0.decision == .autoApplied && !$0.undone }
            : []

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                IdiolectTextField(placeholder: "발음 (예: 넥스트)", text: $newSpoken)
                IdiolectTextField(placeholder: "영문 (Next.js)", text: $newEnglish)
                    .frame(width: 110)
                IdiolectTextField(placeholder: "한글 (넥스트)", text: $newHangul)
                    .frame(width: 95)
                IdiolectMenuPicker(
                    selection: $newPref,
                    title: newPref.label,
                    options: ScriptPreference.allCases.map { ($0, $0.label) }
                )
                .frame(width: 100)
                IdiolectPrimaryButton(title: "추가") {
                    let en = newEnglish.trimmingCharacters(in: .whitespacesAndNewlines)
                    let ko = newHangul.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !en.isEmpty || !ko.isEmpty else { return }
                    coordinator.addLexiconEntry(
                        spoken: newSpoken,
                        english: en.isEmpty ? ko : en,
                        hangul: ko.isEmpty ? en : ko,
                        preference: newPref,
                        scope: scope
                    )
                    newSpoken = ""
                    newEnglish = ""
                    newHangul = ""
                }
            }

            HStack(spacing: 8) {
                IdiolectTextField(placeholder: "치환 단어 검색...", text: $lexiconSearchText)
                    .frame(width: 175)
                Spacer()
                if showGlobalExtras {
                    IdiolectTextField(placeholder: "제거할 습관어 (예: 그니까)", text: $newFiller) {
                        addFiller()
                    }
                    .frame(width: 175)
                    IdiolectSecondaryButton(title: "습관어 추가") { addFiller() }
                }
            }

            if showGlobalExtras && !coordinator.snapshot.customFillers.isEmpty {
                FlowLayout(spacing: 6) {
                    ForEach(coordinator.snapshot.customFillers, id: \.self) { phrase in
                        HStack(spacing: 4) {
                            Text("제거: \(phrase)")
                                .font(.system(size: 11))
                                .foregroundStyle(IdiolectTheme.textPrimary)
                            Button {
                                coordinator.removeFiller(phrase)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(IdiolectTheme.textMuted)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(IdiolectTheme.surfaceInput))
                    }
                }
            }

            Divider().overlay(IdiolectTheme.borderHairline)

            ScrollView {
                LazyVStack(spacing: 0) {
                    if !autoEvents.isEmpty {
                        HStack {
                            Text("최근 자동 반영된 치환 (\(autoEvents.count))")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(IdiolectTheme.textMuted)
                            Spacer()
                            IdiolectGhostButton(title: "기록 비우기") {
                                coordinator.clearLearningEvents()
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.bottom, 4)

                        ForEach(autoEvents.prefix(5)) { ev in
                            HStack(spacing: 8) {
                                Text("\(ev.beforeTerm) → \(ev.afterTerm)")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(IdiolectTheme.textPrimary)
                                Spacer()
                                IdiolectSecondaryButton(title: "되돌리기") {
                                    coordinator.resolveLearningEvent(id: ev.id, action: "undo")
                                }
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 5)
                            Divider().overlay(IdiolectTheme.borderHairline.opacity(0.6))
                        }

                        Spacer().frame(height: 10)
                    }

                    if filtered.isEmpty {
                        Text(entries.isEmpty
                             ? (scope == nil ? "등록된 공용 치환 규칙이 없습니다." : "이 앱 전용 치환 규칙이 없습니다. 공용 치환 단어장이 기본으로 적용됩니다.")
                             : "'\(lexiconSearchText)'와 일치하는 치환 규칙이 없습니다.")
                            .font(.system(size: 12))
                            .foregroundStyle(IdiolectTheme.textMuted)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 28)
                    } else {
                        ForEach(filtered) { entry in
                            HStack(spacing: 10) {
                                if entry.englishForm == entry.hangulForm,
                                   let spoken = entry.spokenForms.first,
                                   spoken != entry.hangulForm {
                                    Text(spoken)
                                        .font(.system(size: 12))
                                        .foregroundStyle(IdiolectTheme.textSecondary)
                                    Text("→")
                                        .foregroundStyle(IdiolectTheme.textMuted)
                                    Text(entry.hangulForm)
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundStyle(IdiolectTheme.textPrimary)
                                } else {
                                    Text(entry.englishForm)
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundStyle(IdiolectTheme.textPrimary)
                                    Text("↔")
                                        .foregroundStyle(IdiolectTheme.textMuted)
                                    Text(entry.hangulForm)
                                        .font(.system(size: 12))
                                        .foregroundStyle(IdiolectTheme.textSecondary)
                                }
                                if highlightedLexiconIds.contains(entry.id) || coordinator.unseenLexiconIds.contains(entry.id) {
                                    newPillBadge
                                }
                                Spacer()
                                IdiolectMenuPicker(
                                    selection: Binding(
                                        get: { entry.preference },
                                        set: { coordinator.updateLexiconPreference(id: entry.id, preference: $0) }
                                    ),
                                    title: entry.preference.label,
                                    options: ScriptPreference.allCases.map { ($0, $0.label) }
                                )
                                .frame(width: 105)

                                if scope != nil {
                                    Button {
                                        coordinator.promoteLexiconToGlobal(id: entry.id)
                                    } label: {
                                        Text("공용")
                                            .font(.system(size: 10.5, weight: .medium))
                                            .foregroundStyle(IdiolectTheme.textSecondary)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 3)
                                            .background(
                                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                                    .fill(IdiolectTheme.surfaceInput)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                    .help("공용 치환 단어장으로 승격")
                                }

                                Button {
                                    coordinator.deleteLexicon(id: entry.id)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 11))
                                        .foregroundStyle(IdiolectTheme.textMuted)
                                        .frame(width: 22, height: 22)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 7)
                            Divider().overlay(IdiolectTheme.borderHairline.opacity(0.6))
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .obsidianCard(cornerRadius: 10, padding: 14)
    }

    private func commitVocab(scopeKey: String, appName: String) {
        let trimmed = newVocabInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        coordinator.addRecognitionVocab(rawInput: trimmed, scopeKey: scopeKey, appName: appName)
        newVocabInput = ""
    }

    private func saveEditedVocab(_ entry: RecognitionVocabEntry) {
        coordinator.updateRecognitionVocab(
            id: entry.id,
            newTerm: editingVocabText,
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
