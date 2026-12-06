import Foundation

struct ReleaseNoteEntry: Identifiable, Equatable, Sendable {
    let version: String
    let date: String
    let headline: String
    let highlights: [String]

    var id: String { version }
}

enum ReleaseNotesCatalog {
    static let lastSeenVersionKey = "idiolect.last_seen_version"

    static let all: [ReleaseNoteEntry] = [
        ReleaseNoteEntry(
            version: "0.2.0",
            date: "2026-12-07",
            headline: "Idiolect-ASR v0.3 · 자동 소음 억제 · 새 홈 & 내 단어 통합",
            highlights: [
                "전용 모델 Idiolect-ASR 0.6B (v0.3): 양방향 단어장 언어 준수(영문/한글), 다중 한영 스위칭, 숫자·단위(512MB, 3시 30분, 35%) 자동 변환, 소음·고속 발화 강건성 강화",
                "제로-컨피그 자동 배경 소음 억제: 조용한 방에서는 원음 그대로 통과하고, 에어컨·팬·카페 잡음이 감지될 때만 Rust DSP가 자동으로 걸러냅니다",
                "Personal LoRA 자동 재적응: 베이스 모델이 업데이트되면 기존 발화 샘플로 새 모델에 맞춰 백그라운드에서 자동으로 다시 적응합니다",
                "홈 화면 개편: 쓰다듬기에 반응하는 강아지 컴패니언과 스크롤 가능한 최근 입력 기록(복사 · 인라인 수정 학습)",
                "내 단어 단일 리스트 통합: 복잡했던 어휘 사전/치환 단어장 탭과 되돌리기 버튼을 정리하고 행 전체 클릭 영역을 개선했습니다",
                "GitHub Releases 자동 업데이트 확인: 새 버전 출시 시 홈 화면과 설정에서 바로 알려줍니다"
            ]
        ),
        ReleaseNoteEntry(
            version: "0.1.0",
            date: "2026-12-07",
            headline: "첫 오픈소스 릴리즈",
            highlights: [
                "Apple 온디바이스(0 MB) 및 Idiolect-ASR 0.6B (8-bit MLX) 2-모드 로컬 음성 입력",
                "외부 크레이트 0개 Rust 정제 코어(<1ms) 및 순수 CoreAudio HAL 블루투스 A2DP 보호",
                "Dynamic Notch HUD, 온보딩 5문장 보이스 캘리브레이션, macOS .dmg / Homebrew 배포"
            ]
        )
    ]

    static var currentEntry: ReleaseNoteEntry? {
        let cur = AppUpdateChecker.normalizedVersion(AppUpdateChecker.currentVersion)
        return all.first { $0.version == cur } ?? all.first
    }

    static func unseenEntryOnLaunch() -> ReleaseNoteEntry? {
        let cur = AppUpdateChecker.normalizedVersion(AppUpdateChecker.currentVersion)
        let seen = UserDefaults.standard.string(forKey: lastSeenVersionKey)
        guard seen != cur else { return nil }
        return currentEntry
    }

    static func markCurrentVersionSeen() {
        let cur = AppUpdateChecker.normalizedVersion(AppUpdateChecker.currentVersion)
        UserDefaults.standard.set(cur, forKey: lastSeenVersionKey)
    }
}
