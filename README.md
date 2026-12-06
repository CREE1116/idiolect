<p align="center">
  <img src="assets/readme/hero-banner.svg" alt="Idiolect — 쓸수록 내 말귀를 알아듣는 1인용 로컬 macOS 음성 입력기" width="100%" />
</p>

<p align="center">
  <a href="https://github.com/CREE1116/idiolect/actions/workflows/ci.yml"><img src="https://github.com/CREE1116/idiolect/actions/workflows/ci.yml/badge.svg" alt="CI" /></a>
  <a href="https://github.com/CREE1116/idiolect/releases"><img src="https://img.shields.io/github/v/release/CREE1116/idiolect?color=141413&label=release" alt="Release" /></a>
  <a href="https://cree1116.github.io/idiolect/"><img src="https://img.shields.io/badge/docs-cree1116.github.io%2Fidiolect-15803D" alt="Website & Docs" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-52524D" alt="MIT License" /></a>
  <img src="https://img.shields.io/badge/platform-macOS%2015%2B%20(Apple%20Silicon)-141413" alt="macOS 15+" />
</p>

<p align="center">
  <a href="https://cree1116.github.io/idiolect/"><b>공식 웹사이트</b></a> ·
  <a href="https://cree1116.github.io/idiolect/docs/"><b>공식 문서</b></a> ·
  <a href="#설치"><b>빠른 설치</b></a> ·
  <a href="#어떻게-동작하나요"><b>아키텍처</b></a> ·
  <a href="CHANGELOG.md"><b>변경 이력</b></a>
</p>

---

> **클라우드 전송 없음. 구독료 없음. 팝업 방해 없음.**
> `오른쪽 Option` 키를 누르고 평소처럼 말하세요. 쓸수록 **내 어휘, 내 오타 패턴, 내 발음과 말투**에 조용히 맞춰지는 1인용 로컬 macOS 음성 입력기입니다.

### 말한 대로, 하지만 훨씬 깔끔하게

| 내가 실제로 말한 문장 | Idiolect가 커서에 입력하는 문장 | 적용된 기능 |
| :--- | :--- | :--- |
| `"어... 리액트로 풀리퀘스트 올릴게요"` | `React로 PR 올릴게요` | 추임새 제거 + 한영 조사(`로`) 보존 |
| `"두 시 아니 세 시에 슬랙으로 말고 메일로 보내줘"` | `세 시에 메일로 보내줘` | 자가 정정(Self-Repair) 자동 반영 |
| `"내일 점심에 뭐 먹지"` | `내일 점심에 뭐 먹지?` | 의문사 `"뭐"` 보존 + 문장부호 복원 |
| *(입력 후 `"애별"` → `"앱별"` 수정)* | 다음부터 해당 앱에서 `앱별` 자동 교정 | 무음 사후 수정 학습 (`NEW` 배지) |
| *(입력 후 `"화요일"` → `"목요일"` 수정)* | 학습 자동 차단 (사전 오염 방지) | 자모·음차 유사도 Anti-Poisoning |

---

## 어떻게 동작하나요

<p align="center">
  <img src="assets/readme/pipeline-diagram.svg" alt="Idiolect End-to-End Local Voice Pipeline" width="100%" />
</p>

### 2-모드 온디바이스 음성 엔진

| 모드 | 용량 | 지연 시간 | 특징 |
| :--- | :---: | :---: | :--- |
| **기본 · Apple 온디바이스** | `0 MB` | 실시간 | 별도 다운로드 없이 즉시 동작 + `<1ms` Rust 1층 정제 |
| **고급 · [Idiolect-ASR 0.6B (MLX)](https://huggingface.co/lCREEl/idiolect-asr-0.6b-koen-v0.3-8bit)** | `~960 MB` (8-bit) | `~200–300ms` | 한국어·한영 1-Pass 파인튜닝 + **양방향 `vocab=` 언어 준수** + **숫자/단위 ITN** + **Personal LoRA (`r=4`)** |

---

## 쓸수록 똑똑해지는 3층 개인화

<p align="center">
  <img src="assets/readme/personalization-loop.svg" alt="3-Layer Personalization Architecture" width="100%" />
</p>

- **어휘 사전 (`앱별 → 공용`, App-Corpus TF-IDF)**: 각 앱을 하나의 문서로 보고 TF-IDF로 유의미하게 반복되는 전문용어·고유명사를 해당 앱 사전에 자동 편입합니다. 여러 앱에서 공통으로 반복되면 `공용`으로 자동 승격됩니다.
- **치환 단어장 (`앱별 → 공용`, 무음 수정 학습)**: 받아쓰기 직후 오타를 고치면 확인 팝업 없이 해당 앱의 치환 단어장에 자동 등록됩니다. 다른 앱에서도 같은 수정이 반복되면 `공용`으로 승격되며, 확인 전까지 `NEW` 배지로 조용히 표시됩니다.
- **Personal LoRA (`r=4`)**: 온보딩 5문장 보이스 캘리브레이션이나 사후 수정 시 원본 음성은 즉시 폐기하고 익명화된 `audio_tower` 특징만 추출해 내 발음·말투·습관에 적응합니다.

---

## macOS 하드웨어 디테일

- **MacBook Dynamic Notch HUD**: 물리 노치에서 120Hz 스프링으로 부드럽게 펼쳐지는 미니멀 다크 HUD
- **블루투스 헤드폰 A2DP 스테레오 보호**: 순수 CoreAudio HAL(`AudioDeviceCreateIOProcIDWithBlock`)로 내장 마이크에서 직접 수음해 음악 음질이 모노(HFP)로 떨어지지 않습니다
- **단축키 비간섭 PTT**: `140ms` 그레이스 윈도우로 다른 조합 단축키를 방해하지 않으며, `Esc`로 즉시 취소 가능
- **시스템 라이트/다크 모드 자동 추종**: 라이트 모드(웜 아이보리 + 잉크 블랙 아웃라인)와 다크 모드(웜 차콜 + 아이보리 아웃라인) 자동 전환

---

## 설치

### macOS 패키지 (`.dmg`) 직접 다운로드 (권장)

1. [최신 릴리즈(`Idiolect-macos-arm64.dmg`)](https://github.com/CREE1116/idiolect/releases/latest/download/Idiolect-macos-arm64.dmg)를 다운로드해 엽니다.
2. `Idiolect.app`을 `Applications` 폴더로 드래그합니다.
3. 첫 실행 시 macOS 보안 경고가 뜨면 앱을 **우클릭 → 열기**하거나 아래 명령을 한 번 실행합니다:
   ```bash
   xattr -cr /Applications/Idiolect.app
   ```

### Homebrew (개발자용)

```bash
brew tap CREE1116/idiolect https://github.com/CREE1116/idiolect
brew install --cask idiolect
```

### 원라인 설치 스크립트

```bash
curl -fsSL https://raw.githubusercontent.com/CREE1116/idiolect/main/install.sh | bash
```

### 소스에서 직접 빌드

> 요구 사항: macOS 15+ (Apple Silicon), Xcode Command Line Tools (`swift` 6.0+), Rust (`cargo`)

```bash
git clone https://github.com/CREE1116/idiolect.git
cd idiolect

# 1. Rust 코어 테스트 (22개)
cargo test --workspace

# 2. 통합 빌드 & dist/Idiolect.app 패키징
./scripts/build_app.sh

# 3. FFI 및 파이프라인 셀프 테스트 (8개)
./dist/Idiolect.app/Contents/MacOS/IdiolectApp --self-test

# 4. 실행
open ./dist/Idiolect.app
```

---

## 프로젝트 구조

```text
├── Sources/IdiolectApp/          # Swift 6 네이티브 macOS 앱 (CoreAudio HAL, AX, Dynamic Notch, MLX 클라이언트)
├── crates/idiolect-core/         # 외부 크레이트 0개 Rust 정적 라이브러리 (치환, 연음/퍼지 매칭, 음운 라우터, SQLite, AEC)
├── scripts/
│   ├── build_app.sh              # Rust + Swift 6 통합 빌드 및 .app 번들 패키징
│   └── idiolect_asr_daemon.py    # 전용 로컬 MLX 상주 데몬 (8-bit 추론, 유휴 슬립, Personal LoRA 학습)
├── training/idiolect-asr/        # Idiolect-ASR 0.6B 데이터셋·LoRA SFT·평가·MLX 8-bit 내보내기 파이프라인
├── Casks/idiolect.rb             # Homebrew Cask 정의
├── docs/                         # 공식 문서 Markdown 소스
├── site/                         # GitHub Pages 공식 웹사이트 & 문서
└── assets/                       # AppIcon.svg / AppIcon.icns 및 README SVG 시각자료
```

---

## 라이선스

[MIT License](LICENSE) © 2026 CREE1116
