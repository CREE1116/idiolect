<div align="center">

<img width="112" alt="Idiolect" src="assets/AppIcon.svg" />

# Idiolect

**쓸수록 정확해지는 Mac 음성 입력**

구독료도, 클라우드 전송도 없이. 내 단어와 발음 습관을 맥 안에서 조용히 배웁니다.

[![Download](https://img.shields.io/badge/Mac용_무료_다운로드-1d1d1f?style=for-the-badge&logo=apple&logoColor=white)](https://github.com/CREE1116/idiolect/releases/latest/download/Idiolect-macos-arm64.dmg)
[![Homebrew](https://img.shields.io/badge/Homebrew-FBB040?style=for-the-badge&logo=homebrew&logoColor=white)](#homebrew로-설치)

[![Website](https://img.shields.io/badge/Website-cree1116.github.io/idiolect-15803D)](https://cree1116.github.io/idiolect/)
[![License](https://img.shields.io/badge/License-MIT-6e6e73)](LICENSE)
[![CI](https://github.com/CREE1116/idiolect/actions/workflows/ci.yml/badge.svg)](https://github.com/CREE1116/idiolect/actions/workflows/ci.yml)

<a href="README.md">English</a> · <b>한국어</b> &nbsp;|&nbsp;
<a href="https://cree1116.github.io/idiolect/">웹사이트</a> ·
<a href="#설치">설치</a> ·
<a href="#개발자--연구자용-상세-정보">벤치마크 & 아키텍처</a>

</div>

<p align="center">
  <img src="assets/readme/demo.gif" alt="Idiolect 실시간 음성 입력 데모" width="100%" />
</p>

---

## 주요 기능

- **한 번만 고치면 다음엔 알아서**: 처음엔 다르게 적힌 고유명사나 영문 용어도 입력 직후 한 번만 고쳐두면, 팝업도 설정창도 없이 내 단어와 발음 기억에 자동 저장됩니다.
- **쓸수록 내 목소리에 적응**: 교정 이력이 쌓이면 내 발성·억양에 맞춰 온디바이스로 조용히 적응해 갈수록 더 정확해집니다.
- **추임새 제거 & 숫자·단위 정리**: 어느 앱에서든 오른쪽 `Option` 키를 누르고 말하면, 추임새는 덜어내고 내가 쓰는 용어와 숫자·단위를 깔끔하게 커서 위치에 입력합니다.
- **한·영·일·중 자유 전환**: 앱 안에서 언어를 바꿔도 추가 다운로드 없이 바로 쓸 수 있습니다.
- **100% 내 맥 안에서만**: 외부 서버 전송 0건, 무료·오픈소스. 인터넷이 끊겨도 똑같이 작동합니다.

## 이렇게 입력됩니다

| 내가 말한 말 | Idiolect가 입력한 문장 |
| :--- | :--- |
| `"어... 음... 오늘 회의 내용 정리해서 바로 공유드릴게요"` | `오늘 회의 내용 정리해서 바로 공유드릴게요.` |
| `"어... 수파베이스로 오백십이 메가바이트 배포할게요"` *(내 단어장 반영)* | `Supabase로 512MB 배포할게요.` |
| *(입력 직후 `"Superbase"` → `"Supabase"`로 한 번 수정)* | 다음부터 해당 앱에서 `Supabase` 자동 선택 |
| *(입력 직후 `"화요일"` → `"목요일"`로 내용만 수정)* | 단순 내용 변경은 알아서 걸러내 사전 오염 방지 |

## Idiolect Studio

<p align="center">
  <img src="assets/readme/studio-preview.png" alt="Idiolect Studio 홈과 최근 기록" width="100%" />
</p>

- **최근 입력 기록**: 방금 말한 내용을 원클릭으로 복사하거나, 바로 고쳐서 내 단어에 반영
- **내 단어**: 복잡한 탭 없이 앱별·공용 단어를 한 리스트에서 깔끔하게 관리
- **목소리 적응**: 쌓인 교정 이력으로 내 발음과 억양에 맞춰 원클릭으로 적응 (마스코트 강아지가 함께 상태를 알려줍니다)

## 매일 쓰면서 거슬렸던 디테일까지

- **에어팟 음질 그대로**: 녹음할 때마다 블루투스 이어폰 음질이 뭉개지지 않도록 맥 내장 마이크만 똑똑하게 사용합니다.
- **유튜브·음악 틀고 말해도 OK**: 맥 스피커에서 나오는 소리는 실시간으로 지우고 내 목소리만 받아 적습니다.
- **카페 소음도 알아서 정리**: 조용한 방에선 원본 그대로, 에어컨이나 카페 잡음이 커지면 자동으로 배경 소음만 줄여줍니다.
- **가볍게 시작하고 원할 때 업그레이드**: 별도 다운로드 없는 기본 모드로 바로 시작하고, 원하면 앱 안에서 클릭 한 번으로 온디바이스 AI 모델(`~960MB`)을 켤 수 있습니다.

---

## 설치

> macOS 15 (Sequoia) 이상 · Apple Silicon (M1/M2/M3/M4)

### 직접 다운로드 (권장)

1. [**`Idiolect-macos-arm64.dmg`**](https://github.com/CREE1116/idiolect/releases/latest/download/Idiolect-macos-arm64.dmg)를 내려받아 엽니다.
2. `Idiolect.app`을 **Applications(응용 프로그램)** 폴더로 끌어놓습니다.
3. 오픈소스 앱이라 첫 실행 시 보안 안내가 뜨면 앱을 **우클릭 → 열기** 한 번만 눌러주세요.
   - 열기 버튼이 보이지 않으면 터미널에서 `xattr -cr /Applications/Idiolect.app`을 한 번 실행하면 됩니다.

### Homebrew로 설치

```sh
brew tap CREE1116/idiolect https://github.com/CREE1116/idiolect
brew install --cask idiolect
```

### 사용하기

1. `Idiolect`를 실행하고 마이크·손쉬운 사용 권한을 허용합니다.
2. 메모, 슬랙, 브라우저 등 어느 앱에서든 오른쪽 **`Option`** 키를 누르고 평소처럼 말해보세요.

---

## 개발자 · 연구자용 상세 정보

Idiolect는 오픈소스 온디바이스 모델([`Idiolect-ASR Global v0.6`](https://huggingface.co/lCREEl/idiolect-asr-0.6b-global-v0.6-8bit), `0.96 GB`)과 개인화 엔진([`idiolect-core`](https://pypi.org/project/idiolect-core/))으로 동작합니다. 로컬 Whisper 기준선(`Whisper Large-v3-Turbo`, `1.61 GB`) 대비 **3.5배 빠르고(`158ms` vs `545ms`)**, 한영 혼용 전문용어 재현율은 **13배(`83.9%` vs `6.5%`)** 높습니다.

<details>
<summary><b>📊 벤치마크 상세 결과 보기 (Held-Out & 개인화 하네스)</b></summary>

### 1. 모델 단일 평가 (Held-Out)

[`lCREEl/idiolect-asr-0.6b-global-v0.6-8bit`](https://huggingface.co/lCREEl/idiolect-asr-0.6b-global-v0.6-8bit) (`960 MB`, 8-bit MLX)은 **23,822건의 실제 원어민 육성 및 합성 데이터**로 한국어·영어·일본어·중국어를 단일 모델 1개에 통합 파인튜닝한 오픈 모델입니다.

| 미학습(Held-Out) 평가 항목 | 베이스라인 (`Qwen3-ASR 0.6B`) | **`Idiolect-ASR Global v0.6`** |
| :--- | :---: | :---: |
| **한국어 실제 육성 (`KsponSpeech` / `Zeroth` / `FLEURS`)** | `0.2740` / `0.0295` / `0.0381` | **`0.1536` (-44%) / `0.0234` / `0.0400`** |
| **한영 `vocab=` & 오답 힌트 방어 (Hard-Neg)** | 영문 `30%` · 오답방어 `83.3%` | **영문 `100%` · 다중 `100%` · 오답방어 `91.7%`** |
| **2턴 직전 발화 문맥 (`ctx=`)** | `0.1254` | **`0.0000` (`5/5`, 100%)** |
| **영어 실제 육성 (`DisfluencySpeech` / `FLEURS`)** | `0.1457` (추임새 `55%`) / `0.0541` | **`0.0456` / `0.0398` (-26%)** |
| **일본어 / 중국어 실제 육성 (`FLEURS`) & `vocab=`** | JA `0.1091` · ZH `0.0676` | **JA `0.0755` (`100%`) · ZH `0.0473` (`100%`)** |

### 2. 정식 개인화 하네스 벤치마크 ([`bench/run.py`](bench/README.md))

| 평가 지표 | Handy (`Whisper-v3-Turbo`, 1.61GB) | Idiolect 기존 (`QwenV06Routed`) | **Idiolect 현재 (`Audio RAG V5`, 0.96GB)** |
| :--- | :---: | :---: | :---: |
| **본인 녹음 · 구어체 정리 (`clean.mer`)** | `0.4141` (추임새 `41.7%`) | `0.2929` | **`0.0909` (추임새 `0%`, Handy 대비 -78%)** |
| **본인 녹음 · 한영 영문 재현 (`mix.latin_term_recall`)** | `6.5%` | `67.7%` | **`83.9%` (Handy 대비 13배)** |
| **본인 녹음 · 전문용어 오류율 (`term.b_wer`)** | `0.9355` | `0.3226` | **`0.1613` (Handy 대비 -83%, 기존 대비 -50%)** |
| **본인 녹음 · 수정 후 재현율 (`learn.recall_post`)** | `6.3%` *(학습 불가)* | `75.0%` | **`87.5%`** |
| **본인 녹음 · 발음 적응 (`pron_k30`, 유성 22문장)** | `0.0627` *(고정)* | `0.0627` | **`0.0396` (-36.8%)** |
| **본인 녹음 · 지연 시간 (`p50_ms`)** | `545.4ms` | `133.4ms` | **`158.0ms` (3.5배 빠름)** |
| **공개 데이터 (`public_v0`, n=260) · 한영 영문 재현** | `8.0%` | `80.0%` | **`84.0%` (Handy 대비 10.5배)** |
| **공개 데이터 (`public_v0`, n=260) · `term.b_wer` / `u_wer`** | `0.7174` / `0.4359` | `0.1957` / `0.3095` | **`0.1739` / `0.1740`** |
| **공개 데이터 (`public_v0`, n=260) · 지연 시간 (`p50_ms`)** | `610.8ms` | `166.2ms` | **`195.2ms` (3.1배 빠름)** |

</details>

<details>
<summary><b>🧠 어떻게 동작하나요? (아키텍처 · Audio RAG V5 · 오디오 파이프라인)</b></summary>

<p align="center">
  <img src="assets/readme/architecture-figure-ko.svg" alt="Idiolect 전체 아키텍처 구조도" width="100%" />
</p>

- **1. 목소리 정돈해서 듣기**: Rust DSP로 스피커 에코 제거(AEC) → 배경 소음 억제 → 긴 침묵 압축을 거친 뒤, 내 목소리에 적응된 `audio_tower` 18-layer LayerNorm(`personal_audio_ln`)이 내 발성·억양을 표준 소리 특징(`[T, 1024]`)으로 정렬합니다.
- **2. 해석 직전, 이전 목소리 + 단어 매칭으로 힌트 고르기 (`<1ms`)**: 멀티스케일(`4/6/9`) `Two-Tower v0.3` + Z-score 피크 가드(카운트 기반 Pull · 오인식 Contrastive Push · 탄성 표준음소 앵커)와 가변 음절 슬라이싱 AcousticRAG(Zero Hard-Drop `K=3` 온라인 K-means)를 동시에 조회하고, `OnlineFMReranker` + 자동 조절 `rank_w` + 음소 NMS로 상위 `vocab=` 힌트를 추립니다.
- **3. 힌트 기반 해석 + 이중 검증 보정**: `Idiolect-ASR 0.6B` 디코더가 `mode=clean | vocab=...` 힌트와 소리 특징을 함께 보고 문장을 생성한 뒤, 오디오·음소 이중 검증 Post-Rescue(일반 한국어 오탐 `0건`)와 Rust 앱별 스타일·치환 사전을 적용해 입력합니다.
- **4. 입력 후 조용한 학습 루프**: `PostEditWatcher`가 주입 후 ~20초간 입력창을 지켜보다가(25초 PCM 유지, 중첩 에디터 2단계 AX 읽기) 오인식을 고치면 치환 사전 + 가변 슬라이싱 AcousticRAG + Two-Tower Pull/Push + 온라인 `rank_w`/FM에 즉시 반영합니다. 샘플이 쌓이면 백그라운드에서 Audio-Tower LayerNorm을 재학습하고 Joint Co-Adaptation · `K=3` 병합 · Self-Verify 롤백 게이트로 안전하게 재동기화합니다.

<p align="center">
  <img src="assets/readme/pipeline-diagram-ko.svg" alt="Idiolect 온디바이스 실시간 음성 파이프라인" width="100%" />
</p>

- **Rust DSP 소음 억제**: 조용한 환경(`<-47 dBFS`)에서는 무손실 바이패스, 소음 감지 시 80Hz 하이패스 + 적응형 Wiener 억제 자동 적용.
- **CoreAudio HAL + AEC**: 내장 마이크 단독 수음으로 블루투스 A2DP 스테레오를 보호하고 실시간 스피커 에코 제거 수행.
- **프라이버시**: 모든 개인화 데이터는 로컬 SQLite(`0600`)와 제한 디렉토리(`0700`/`0600`)에만 저장하며 원본 PCM 음성은 즉시 폐기합니다.

</details>

<details>
<summary><b>🛠 소스에서 직접 빌드</b></summary>

> 요구 사항: macOS 15+ (Apple Silicon), Xcode Command Line Tools (`swift` 6.0+), Rust (`cargo`)

```sh
git clone https://github.com/CREE1116/idiolect.git
cd idiolect

cargo test --workspace            # Rust 코어 테스트 (26개)
./scripts/build_app.sh            # dist/Idiolect.app 빌드
./scripts/build_dmg.sh            # dist/Idiolect-macos-arm64.dmg 패키징
open dist/Idiolect.app
```

</details>

---

## 링크 & 라이선스

- [아키텍처 명세서](ARCHITECTURE.md) · [벤치마크 하네스](bench/README.md) · [Python 코어 (`idiolect-core`)](packages/idiolect/README.md) · [Hugging Face 모델 (`Global v0.6`)](https://huggingface.co/lCREEl/idiolect-asr-0.6b-global-v0.6-8bit)
- [CHANGELOG.md](CHANGELOG.md) · [CONTRIBUTING.md](CONTRIBUTING.md) · [SECURITY.md](SECURITY.md) · [MIT License](LICENSE)
