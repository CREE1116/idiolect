<div align="center">
  <img src="assets/AppIcon.svg" width="84" height="84" alt="Idiolect" />
  <h1>Idiolect (개인어)</h1>
  <p><b>빠른 로컬 전사 엔진이자 개인화 Audio RAG 시스템 — macOS 제품 앱과 Python 코어 라이브러리로 제공합니다.</b></p>
  <p>100% 로컬 · Apple Silicon 1-Pass MLX 0.6B Global (<code>v0.6</code> · 한/영/일/중) · <code>idiolect</code> Audio RAG 라이브러리 · 외부 크레이트 0개 Rust 코어</p>

  <p>
    <a href="https://github.com/CREE1116/idiolect/releases/latest/download/Idiolect-macos-arm64.dmg"><img src="https://img.shields.io/badge/Download-macOS%20.dmg-141413?style=flat-square" alt="Download DMG" /></a>
    <a href="https://pypi.org/project/idiolect-core/"><img src="https://img.shields.io/pypi/v/idiolect-core?label=PyPI%20idiolect-core&style=flat-square&color=2563EB" alt="PyPI idiolect-core" /></a>
    <a href="https://huggingface.co/lCREEl/idiolect-asr-0.6b-global-v0.6-8bit"><img src="https://img.shields.io/badge/Hugging%20Face-Idiolect--ASR%20Global%20v0.6-15803D?style=flat-square" alt="Hugging Face Model" /></a>
    <a href="https://cree1116.github.io/idiolect/"><img src="https://img.shields.io/badge/Website%20%26%20Docs-Live-5C5B55?style=flat-square" alt="Website" /></a>
    <a href="https://github.com/CREE1116/idiolect/actions/workflows/ci.yml"><img src="https://github.com/CREE1116/idiolect/actions/workflows/ci.yml/badge.svg" alt="CI" /></a>
    <img src="https://img.shields.io/badge/License-MIT-5C5B55?style=flat-square" alt="MIT License" />
  </p>

  <p>
    <a href="README.md">English</a> · <b>한국어</b> &nbsp;|&nbsp;
    <a href="ARCHITECTURE.md"><b>아키텍처</b></a> ·
    <a href="bench/README.md"><b>벤치마크</b></a> ·
    <a href="#설치"><b>빠른 설치</b></a> ·
    <a href="https://huggingface.co/lCREEl/idiolect-asr-0.6b-global-v0.6-8bit"><b>MLX 모델 카드</b></a>
  </p>
</div>

<p align="center">
  <img src="assets/readme/demo.gif" alt="Idiolect Dynamic Notch HUD & 1-Pass Ko-En Refinement Demo" width="100%" />
</p>

---

## 왜 Idiolect인가요?

오른쪽 `Option` 키를 누르고 평소처럼 말하세요. 추임새는 덜어내고, 한영 혼용과 숫자·단위는 깔끔하게 정돈해 커서 위치에 바로 입력합니다.

| 내가 말한 것 | Idiolect가 입력한 것 | 내부 처리 |
| :--- | :--- | :--- |
| `"어... 수파베이스로 오백십이 메가바이트 배포할게요"` | `Supabase로 512MB 배포할게요.` | 1-Pass 추임새 정리 + Audio RAG 용어 바이어싱 + 숫자·단위 ITN |
| *(입력 후 `"Superbase"` → `"Supabase"` 수정)* | 다음부터 해당 앱에서 `Supabase` 자동 선택 | 1-Shot 발음 프로토타입 EMA + 확정 용어 Phonetic NMS |
| *(흘린 발음 오인식을 몇 번 교정)* | 영어·전문용어 손실 없이 내 발음에만 적응 | 18층 Audio-Tower LayerNorm-Only + L2 Anchor (`132 KB`) |
| *(입력 후 `"화요일"` → `"목요일"` 수정)* | 학습 자동 차단 | 자모·음차 유사도 Anti-Poisoning |

---

## Idiolect Studio

<p align="center">
  <img src="assets/readme/studio-preview.png" alt="Idiolect Studio Home & Recent Dictations" width="100%" />
</p>

- **홈**: 반응형 강아지 컴패니언(클릭 쓰다듬기 · 녹음 중 귀 반응 · 학습 중 끄덕임) + 스크롤 가능한 **최근 입력 기록** (원클릭 복사 · 인라인 수정 학습)
- **내 단어**: 복잡한 탭 구분 없이 **앱별 → 공용 단일 단어 리스트**로 통합. 자주 쓰는 어휘와 사후 수정 교정이 자동으로 쌓이고, 여러 앱에서 반복되면 `공용`으로 승격됩니다.
- **목소리 적응**: 클릭 즉시 잠금 및 실시간 진행률(`step/total · loss`) 표시 + 홈 화면의 **발음 맵(포커스 레이더)**으로 Acoustic RAG 발음 이웃을 직접 탐색할 수 있습니다.

---

## 전용 온디바이스 모델 & 개인화 하네스 (`v0.6` + `Audio RAG V5`)

[`lCREEl/idiolect-asr-0.6b-global-v0.6-8bit`](https://huggingface.co/lCREEl/idiolect-asr-0.6b-global-v0.6-8bit) (`960 MB`, 8-bit MLX)은 **총 23,822건의 실제 원어민 육성 및 합성 데이터**로 **한국어·영어·일본어·중국어**를 단일 모델 1개에 통합 파인튜닝한 오픈 모델입니다. 앱에서 언어를 바꿔도 추가 다운로드가 필요 없습니다.

### 1. 모델 단일 평가 (Held-Out)

| 미학습(Held-Out) 평가 항목 | 베이스라인 (`Qwen3-ASR 0.6B`) | **`Idiolect-ASR Global v0.6`** |
| :--- | :---: | :---: |
| **한국어 실제 육성 (`KsponSpeech` / `Zeroth` / `FLEURS`)** | `0.2740` / `0.0295` / `0.0381` | **`0.1536` (-44%) / `0.0234` / `0.0400`** |
| **한영 `vocab=` & 오답 힌트 방어 (Hard-Neg)** | 영문 `30%` · 오답방어 `83.3%` | **영문 `100%` · 다중 `100%` · 오답방어 `91.7%`** |
| **2턴 직전 발화 문맥 (`ctx=`)** | `0.1254` | **`0.0000` (`5/5`, 100%)** |
| **영어 실제 육성 (`DisfluencySpeech` / `FLEURS`)** | `0.1457` (추임새 `55%`) / `0.0541` | **`0.0456` / `0.0398` (-26%)** |
| **일본어 / 중국어 실제 육성 (`FLEURS`) & `vocab=`** | JA `0.1091` · ZH `0.0676` | **JA `0.0755` (`100%`) · ZH `0.0473` (`100%`)** |

### 2. 정식 개인화 하네스 벤치마크 (`bench/run.py`)

[`bench/`](bench/README.md) 정식 에피소드 벤치마크로 오픈소스 로컬 Whisper 기준선(**Handy 기본 백엔드 `Whisper Large-v3-Turbo`**, `1.61 GB`), Idiolect 기존 하네스(`QwenV06Routed`), 그리고 현재 **`Audio RAG V5` + Joint Co-Adaptation** (`0.96 GB`)을 **본인 녹음(`real_self_v1`, n=265)** 및 **공개 일반화 데이터(`public_v0`, n=260)**에서 정면 비교한 실측 결과입니다.

| 평가 지표 | Handy (`Whisper-v3-Turbo`, 1.61GB) | Idiolect 기존 (`QwenV06Routed`) | **Idiolect 현재 (`Audio RAG V5`, 0.96GB)** |
| :--- | :---: | :---: | :---: |
| **본인 녹음 · 구어체 정리 (`clean.mer`)** | `0.4141` (추임새 `41.7%`) | `0.2929` | **`0.0909` (추임새 `0%`, Handy 대비 -78%)** |
| **본인 녹음 · 한영 영문 재현 (`mix.latin_term_recall`)** | `6.5%` | `67.7%` | **`83.9%` (Handy 대비 13배)** |
| **본인 녹음 · 전문용어 오류율 (`term.b_wer`)** | `0.9355` | `0.3226` | **`0.1613` (Handy 대비 -83%, 기존 대비 -50%)** |
| **본인 녹음 · 수정 후 재현율 (`learn.recall_post`)** | `6.3%` *(학습 불가)* | `75.0%` | **`87.5%`** |
| **본인 녹음 · 검색 재현율 (`retrieval.recall`)** | — | `87.1%` | **`90.3%`** |
| **본인 녹음 · 발음 적응 (`pron_k30`, 유성 22문장)** | `0.0627` *(고정)* | `0.0627` | **`0.0396` (-36.8%)** |
| **본인 녹음 · 지연 시간 (`p50_ms`)** | `545.4ms` | `133.4ms` | **`158.0ms` (3.5배 빠름)** |
| **공개 데이터 (`public_v0`, n=260) · 한영 영문 재현** | `8.0%` | `80.0%` | **`84.0%` (Handy 대비 10.5배)** |
| **공개 데이터 (`public_v0`, n=260) · `term.b_wer` / `u_wer`** | `0.7174` / `0.4359` | `0.1957` / `0.3095` | **`0.1739` / `0.1740`** |
| **공개 데이터 (`public_v0`, n=260) · 지연 시간 (`p50_ms`)** | `610.8ms` | `166.2ms` | **`195.2ms` (3.1배 빠름)** |

### 3. 아키텍처 & 개인화 하네스 핵심 구조

<p align="center">
  <img src="assets/readme/architecture-figure-ko.svg" alt="Idiolect 전체 아키텍처 구조도 (Figure 1)" width="100%" />
</p>

- **2-모드 엔진**: 별도 다운로드 없는 **`0 MB` Apple 온디바이스 기본 모드**(Rust 경량 후처리 사용)와 **`~960 MB` Idiolect-ASR 0.6B Global v0.6 (MLX)** 모드를 자유롭게 전환합니다. MLX 모드에서는 Apple 음성이 실시간 자막 초안(HUD)만 담당하고, 최종 전사는 Qwen이 엔드투엔드로 처리하며 **Rust 텍스트 리파인 휴리스틱은 바이패스**합니다.
- **Audio RAG V5 (`<1ms`, 순수 NumPy [`packages/idiolect`](packages/idiolect/README.md))**:
  - **Qwen 전용 Two-Tower (`0.71 MB`) + 1-Shot 발음 프로토타입 EMA**: 방금 말한 오디오 벡터를 전체 사전과 직접 매칭하고, 교정된 용어는 내 실제 발음 벡터로 즉시 보정합니다.
  - **Clean Salient-Only Acoustic RAG**: 일반 동사/부사 오염을 차단하고 핵심 고유명사·전문용어만 저장해 평균 주입 후보 수를 `8.02 → 2.64`개로 줄였습니다.
  - **Confirmed-Only Phonetic NMS (`>= 0.70`) + Online Wide+FM 리랭커**: 발음이 겹치는 오답 후보(`Superbase` vs `Supabase`)를 확정 이력 기준으로 억제하고, 앱·직전 문맥·언어에 맞게 최적 후보(`vocab ≤ 8`)만 주입합니다.
- **Audio-Tower 18층 LayerNorm-Only 발음 적응 & Joint Co-Adaptation (`132 KB`, `~8초`)**: 28층 LLM 디코더는 **100% 동결**해 영어 혼용·RAG 능력을 완벽히 보존하면서, `audio_tower` 전체 18개 레이어의 `66K` LayerNorm 파라미터만 **Audio-Feature L2 Anchor(`L = L_CE + λ·‖af − af₀‖₂²`, `λ=2.0`)**와 함께 학습하고 직후 `refine_from_history()`로 추천 시스템까지 함께 재정렬합니다.

---

## 오디오 & 프라이버시 설계

<p align="center">
  <img src="assets/readme/pipeline-diagram-ko.svg" alt="Idiolect 100% 온디바이스 실시간 음성 파이프라인" width="100%" />
</p>

- **제로-컨피그 자동 배경 소음 억제 (Rust DSP)**: 조용한 방(`<-47 dBFS`)에서는 **무손실 바이패스**, 에어컨·팬·카페 잡음이 감지되면 **80Hz 하이패스 + 적응형 Wiener 억제**를 자동으로 켭니다.
- **블루투스 A2DP 스테레오 음질 보호**: 순수 CoreAudio HAL로 내장 마이크만 수음해 블루투스 이어폰이 모노(HFP)로 떨어지지 않습니다.
- **실시간 스피커 에코 제거 (AEC)**: 내장 스피커로 유튜브·음악을 틀어둔 채 말해도 스피커 소리만 제거합니다.
- **100% 로컬 전용**: 외부 서버 전송 0건. 모든 개인화 데이터는 로컬 SQLite(`0600`)와 제한된 로컬 디렉토리(`0700`/`0600`)에만 보관되며, 발음 적응 시에도 원본 PCM 음성은 저장하지 않고 즉시 폐기합니다.

---

## 설치

### macOS 패키지 (`.dmg`) 직접 다운로드 (권장)

1. [최신 릴리즈(`Idiolect-macos-arm64.dmg`)](https://github.com/CREE1116/idiolect/releases/latest/download/Idiolect-macos-arm64.dmg)를 다운로드해 엽니다.
2. `Idiolect.app`을 `Applications` 폴더로 드래그합니다.
3. 미공증(ad-hoc) 빌드이므로 첫 실행 시 macOS 보안 경고가 뜨면 앱을 **우클릭 → 열기**하거나 아래 명령을 한 번 실행합니다:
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

cargo test --workspace            # Rust 코어 테스트 (26개)
./scripts/build_app.sh            # dist/Idiolect.app 빌드
./scripts/build_dmg.sh            # dist/Idiolect-macos-arm64.dmg 패키징
open dist/Idiolect.app
```

---

## 문서 & 라이선스

- [아키텍처 명세서](ARCHITECTURE.md) · [벤치마크 하네스](bench/README.md) · [코어 라이브러리 (`packages/idiolect`)](packages/idiolect/README.md) · [Hugging Face 모델 (`Global v0.6`)](https://huggingface.co/lCREEl/idiolect-asr-0.6b-global-v0.6-8bit)
- [CHANGELOG.md](CHANGELOG.md) · [CONTRIBUTING.md](CONTRIBUTING.md) · [SECURITY.md](SECURITY.md)
- MIT License — 자세한 내용은 [LICENSE](LICENSE)를 참고하세요.
