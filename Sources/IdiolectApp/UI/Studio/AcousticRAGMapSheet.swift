import SwiftUI

struct AcousticRAGMapSheet: View {
    @Bindable var coordinator: DictationCoordinator
    @Environment(\.dismiss) private var dismiss

    @State private var mapData: AcousticRAGMapResponse?
    @State private var isLoading = true
    @State private var selectedNodeId: Int?
    @State private var filterLanguage: String = "All"
    @State private var searchText: String = ""

    private let languageFilters = ["All", "Korean", "English", "Japanese", "Chinese"]

    private var filteredNodes: [AcousticRAGNode] {
        guard let nodes = mapData?.nodes else { return [] }
        let byLang = (filterLanguage == "All") ? nodes : nodes.filter { $0.language == filterLanguage }
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return byLang }
        return byLang.filter {
            $0.term.lowercased().contains(q) || $0.app_bundle.lowercased().contains(q)
        }
    }

    private var selectedNode: AcousticRAGNode? {
        guard let allNodes = mapData?.nodes, !allNodes.isEmpty else { return nil }
        if let sid = selectedNodeId, let found = allNodes.first(where: { $0.id == sid }) {
            return found
        }
        return filteredNodes.first ?? allNodes.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(coordinator.t("발음 벡터 기억 탐색", "Acoustic Memory Explorer", ja: "発音ベクトル記憶エクスプローラー", zh: "发音向量记忆浏览器"))
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(IdiolectTheme.textPrimary)
                    Text(coordinator.t(
                        "단어를 선택하면 내 발음 공간에서 가장 가까운 이웃들을 거리순으로 보여줍니다. 이웃을 눌러 계속 탐색할 수 있습니다.",
                        "Select any word to see its closest phonetic neighbors by distance. Click any neighbor to jump and explore.",
                        ja: "単語を選ぶと発音が近い単語を距離順に表示します。周囲の単語をクリックして連続探索できます。",
                        zh: "选择任意词汇即可按声学距离查看最相近的词。点击任意相邻词可继续跳转探索。"
                    ))
                    .font(.system(size: 11.5))
                    .foregroundStyle(IdiolectTheme.textSecondary)
                }

                Spacer()

                Button {
                    Task { await reloadMap() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(IdiolectTheme.textSecondary)
                        .padding(6)
                        .background(RoundedRectangle(cornerRadius: 6).fill(IdiolectTheme.surfaceElevated))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(IdiolectTheme.textMuted)
                        .padding(6)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            Divider().overlay(IdiolectTheme.borderHairline)

            // Main Split: Left Searchable List + Right Radial Focus Radar
            HStack(spacing: 0) {
                leftListPane
                    .frame(width: 240)

                Divider().overlay(IdiolectTheme.borderHairline)

                rightRadarPane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: 820, height: 540)
        .background(IdiolectTheme.canvasBg)
        .task {
            await reloadMap()
        }
    }

    // MARK: - Left Searchable Word List

    private var leftListPane: some View {
        VStack(alignment: .leading, spacing: 10) {
            IdiolectTextField(
                placeholder: coordinator.t("단어 검색...", "Search words...", ja: "単語を検索...", zh: "搜索词汇..."),
                text: $searchText
            )

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(languageFilters, id: \.self) { lang in
                        let active = (filterLanguage == lang)
                        Button {
                            filterLanguage = lang
                        } label: {
                            Text(lang)
                                .font(.system(size: 10.5, weight: active ? .semibold : .medium))
                                .foregroundStyle(active ? IdiolectTheme.primaryButtonFg : IdiolectTheme.textSecondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3.5)
                                .background(
                                    Capsule().fill(active ? IdiolectTheme.primaryButtonBg : IdiolectTheme.surfaceElevated)
                                )
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if isLoading {
                Spacer()
                HStack { Spacer(); ProgressView().controlSize(.small); Spacer() }
                Spacer()
            } else if filteredNodes.isEmpty {
                Spacer()
                Text(coordinator.t("표시할 발음 기억이 없습니다.", "No matching voice memories.", ja: "該当する発音記憶がありません。", zh: "没有匹配的发音记忆。"))
                    .font(.system(size: 12))
                    .foregroundStyle(IdiolectTheme.textMuted)
                    .frame(maxWidth: .infinity, alignment: .center)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 3) {
                        ForEach(filteredNodes) { node in
                            let isSel = (selectedNode?.id == node.id)
                            Button {
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                                    selectedNodeId = node.id
                                }
                            } label: {
                                HStack(spacing: 8) {
                                    Circle()
                                        .fill(node.is_correction ? IdiolectTheme.statusEmerald : IdiolectTheme.textMuted.opacity(0.6))
                                        .frame(width: 7, height: 7)

                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(node.term)
                                            .font(.system(size: 12.5, weight: isSel ? .semibold : .medium))
                                            .foregroundStyle(IdiolectTheme.textPrimary)
                                            .lineLimit(1)
                                        Text(shortAppName(node.app_bundle).isEmpty ? node.language : "\(node.language) · \(shortAppName(node.app_bundle))")
                                            .font(.system(size: 10))
                                            .foregroundStyle(IdiolectTheme.textMuted)
                                            .lineLimit(1)
                                    }

                                    Spacer()

                                    Text("\(node.count)")
                                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                        .foregroundStyle(isSel ? IdiolectTheme.statusEmerald : IdiolectTheme.textMuted)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(IdiolectTheme.surfaceElevated))
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 7)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(isSel ? IdiolectTheme.surfaceElevated : Color.clear)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(isSel ? IdiolectTheme.borderHairline : Color.clear, lineWidth: 1)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            if let data = mapData {
                Text(coordinator.t(
                    "총 \(data.nodes.count)개 단어 · \(data.total_vectors)개 발음 조각",
                    "\(data.nodes.count) words · \(data.total_vectors) audio chunks",
                    ja: "計 \(data.nodes.count)語 · \(data.total_vectors)断片",
                    zh: "共 \(data.nodes.count) 词 · \(data.total_vectors) 声学片段"
                ))
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(IdiolectTheme.textMuted)
            }
        }
        .padding(14)
        .background(IdiolectTheme.surfaceSidebar.opacity(0.45))
    }

    // MARK: - Right Focus Radial Radar (Zero Overlap Ego-Network)

    private var rightRadarPane: some View {
        VStack(spacing: 0) {
            if let center = selectedNode {
                // Top Info Strip for Selected Word
                HStack(spacing: 10) {
                    Text(center.term)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(IdiolectTheme.textPrimary)

                    if center.is_correction {
                        IdiolectBadge(text: coordinator.t("수정 학습됨", "Corrected", ja: "修正学習", zh: "纠错学习"), tone: .active)
                    } else {
                        Text(coordinator.t("일반 발화", "Spoken", ja: "通常発話", zh: "自然发声"))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(IdiolectTheme.textMuted)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(IdiolectTheme.surfaceElevated))
                    }

                    Spacer()

                    Text("\(center.language)\(center.app_bundle.isEmpty ? "" : " · \(shortAppName(center.app_bundle))") · \(center.count)x")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(IdiolectTheme.textMuted)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)

                Divider().overlay(IdiolectTheme.borderHairline)

                // Radial Ego-Graph Canvas
                GeometryReader { geo in
                    let cx = geo.size.width / 2
                    let cy = geo.size.height / 2
                    let maxR = min(geo.size.width, geo.size.height) * 0.39
                    let neighbors = Array(center.neighbors.prefix(8))

                    ZStack {
                        // Concentric similarity rings (90%, 75%, 60%) + connecting lines
                        Canvas { ctx, _ in
                            let ringRatios: [(CGFloat, String)] = [(0.42, "90%"), (0.72, "75%"), (1.0, "60%")]
                            for (ratio, _) in ringRatios {
                                let r = maxR * ratio
                                let rect = CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)
                                ctx.stroke(
                                    Path(ellipseIn: rect),
                                    with: .color(Color.gray.opacity(0.16)),
                                    style: StrokeStyle(lineWidth: 1, dash: [4, 4])
                                )
                            }

                            for (idx, nb) in neighbors.enumerated() {
                                let pt = neighborPoint(idx: idx, total: neighbors.count, sim: nb.similarity, cx: cx, cy: cy, maxR: maxR)
                                var line = Path()
                                line.move(to: CGPoint(x: cx, y: cy))
                                line.addLine(to: pt)
                                let alpha = max(0.18, min(0.75, (nb.similarity - 0.35) * 1.1))
                                ctx.stroke(
                                    line,
                                    with: .color(IdiolectTheme.statusEmerald.opacity(alpha)),
                                    lineWidth: nb.similarity >= 0.80 ? 2.0 : 1.2
                                )
                            }
                        }

                        // Subtle ring similarity labels on top vertical axis
                        ForEach([(0.42, "90%"), (0.72, "75%"), (1.0, "60%")], id: \.1) { ratio, label in
                            Text(label)
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundStyle(IdiolectTheme.textMuted.opacity(0.65))
                                .position(x: cx, y: cy - maxR * CGFloat(ratio) - 8)
                        }

                        // Neighbor Pills (evenly spaced around circle -> ZERO overlap!)
                        ForEach(Array(neighbors.enumerated()), id: \.element.self) { idx, nb in
                            let pt = neighborPoint(idx: idx, total: neighbors.count, sim: nb.similarity, cx: cx, cy: cy, maxR: maxR)
                            let targetNode = mapData?.nodes.first(where: { $0.term == nb.term })

                            Button {
                                if let t = targetNode {
                                    withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                                        selectedNodeId = t.id
                                    }
                                }
                            } label: {
                                HStack(spacing: 5) {
                                    Text(nb.term)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(IdiolectTheme.textPrimary)
                                        .lineLimit(1)
                                    Text("\(Int(round(nb.similarity * 100)))%")
                                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                                        .foregroundStyle(IdiolectTheme.statusEmerald)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(
                                    Capsule()
                                        .fill(IdiolectTheme.surfaceCard)
                                        .overlay(
                                            Capsule()
                                                .strokeBorder(
                                                    nb.similarity >= 0.80
                                                        ? IdiolectTheme.statusEmerald.opacity(0.65)
                                                        : IdiolectTheme.borderHairline,
                                                    lineWidth: nb.similarity >= 0.80 ? 1.4 : 1
                                                )
                                        )
                                )
                                .shadow(color: Color.black.opacity(0.14), radius: 4, y: 2)
                                .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .position(pt)
                        }

                        // Center Focus Node
                        VStack(spacing: 2) {
                            Text(center.term)
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(IdiolectTheme.primaryButtonFg)
                                .lineLimit(1)
                            Text(coordinator.t("선택됨", "Focus", ja: "選択中", zh: "当前"))
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(IdiolectTheme.primaryButtonFg.opacity(0.75))
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(
                            Capsule()
                                .fill(IdiolectTheme.primaryButtonBg)
                                .shadow(color: IdiolectTheme.statusEmerald.opacity(0.28), radius: 10)
                        )
                        .position(x: cx, y: cy)
                    }
                }
            } else {
                Spacer()
                Text(coordinator.t(
                    "아직 쌓인 발음 기억이 없습니다. 몇 문장 말해보면 여기에 자동으로 나타납니다.",
                    "No acoustic memories yet. Dictate a few sentences and they will appear here.",
                    ja: "発音記憶はまだありません。いくつか話すとここに表示されます。",
                    zh: "还没有发音记忆，说几句话后会自动显示在这里。"
                ))
                .font(.system(size: 13))
                .foregroundStyle(IdiolectTheme.textMuted)
                Spacer()
            }
        }
    }

    private func neighborPoint(idx: Int, total: Int, sim: Double, cx: CGFloat, cy: CGFloat, maxR: CGFloat) -> CGPoint {
        // Start from -60 deg and space evenly around the circle so labels never collide
        let angle = -Double.pi / 2.6 + (2.0 * Double.pi * Double(idx)) / Double(max(1, total))
        // Higher similarity -> closer to center (clamp sim between 0.50 and 0.98)
        let clamped = max(0.50, min(0.98, sim))
        let normDist = (1.0 - (clamped - 0.50) / 0.48) // 0.98 -> ~0, 0.50 -> 1
        let radius = maxR * CGFloat(0.40 + normDist * 0.62)
        return CGPoint(
            x: cx + cos(angle) * radius,
            y: cy + sin(angle) * radius
        )
    }

    private func shortAppName(_ bundleId: String) -> String {
        bundleId.split(separator: ".").last.map(String.init) ?? bundleId
    }

    private func reloadMap() async {
        isLoading = true
        let res = await coordinator.fetchAcousticRAGMap()
        mapData = res
        if selectedNodeId == nil {
            selectedNodeId = res?.nodes.first?.id
        }
        isLoading = false
    }
}
