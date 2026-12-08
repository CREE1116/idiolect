<div align="center">
  <img src="assets/AppIcon.svg" width="84" height="84" alt="Idiolect" />
  <h1>Idiolect (개인어)</h1>
  <p><b>쓸수록 내 말귀를 알아듣는 1인용 로컬 macOS 음성 입력기</b></p>
  <p>클라우드 전송 없음 · Apple Silicon 1-Pass MLX 0.6B Global (<code>v0.5</code> · 한/영/일/중) · 외부 크레이트 0개 Rust 코어</p>

  <p>
    <a href="https://github.com/CREE1116/idiolect/releases/latest/download/Idiolect-macos-arm64.dmg"><img src="https://img.shields.io/badge/Download-macOS%20.dmg-141413?style=flat-square" alt="Download DMG" /></a>
    <a href="https://huggingface.co/lCREEl/idiolect-asr-0.6b-global-v0.5-8bit"><img src="https://img.shields.io/badge/Hugging%20Face-Idiolect--ASR%20Global%20v0.5-15803D?style=flat-square" alt="Hugging Face Model" /></a>
    <a href="https://cree1116.github.io/idiolect/"><img src="https://img.shields.io/badge/Website%20%26%20Docs-Live-5C5B55?style=flat-square" alt="Website" /></a>
    <a href="https://github.com/CREE1116/idiolect/actions/workflows/ci.yml"><img src="https://github.com/CREE1116/idiolect/actions/workflows/ci.yml/badge.svg" alt="CI" /></a>
    <img src="https://img.shields.io/badge/License-MIT-5C5B55?style=flat-square" alt="MIT License" />
  </p>

  <p>
    <a href="https://cree1116.github.io/idiolect/"><b>공식 웹사이트</b></a> ·
    <a href="https://cree1116.github.io/idiolect/docs/"><b>공식 문서</b></a> ·
    <a href="#설치"><b>빠른 설치</b></a> ·
    <a href="https://huggingface.co/lCREEl/idiolect-asr-0.6b-global-v0.5-8bit"><b>MLX 모델 카드</b></a>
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
| `"어... 수파베이스로 오백십이 메가바이트 배포할게요"` | `Supabase로 512MB 배포할게요.` | 추임새 제거 + 단어장 영문 준수 + 숫자·단위 ITN |
| `"두 시 아니 세 시에 슬랙으로 말고 메일로 보내줘"` | `세 시에 메일로 보내줘.` | 말하다 고친 내용만 자동 반영 |
| `"내일 점심에 뭐 먹지"` | `내일 점심에 뭐 먹지?` | 의문사 보존 + 문장부호 복원 |
| *(입력 후 `"애별"` → `"앱별"` 수정)* | 다음부터 해당 앱에서 `앱별` 자동 교정 | 팝업 없이 오타 자동 학습 (`NEW` 배지) |
| *(입력 후 `"화요일"` → `"목요일"` 수정)* | 학습 자동 차단 | 자모·음차 유사도 Anti-Poisoning |

---

## Idiolect Studio

<p align="center">
  <img src="assets/readme/studio-preview.png" alt="Idiolect Studio Home & Recent Dictations" width="100%" />
</p>

- **홈**: 반응형 강아지 컴패니언(클릭 쓰다듬기 · 녹음 중 귀 반응 · 학습 중 끄덕임) + 스크롤 가능한 **최근 입력 기록** (원클릭 복사 · 인라인 수정 학습)
- **내 단어**: 복잡한 탭 구분 없이 **앱별 → 공용 단일 단어 리스트**로 통합. 자주 쓰는 어휘와 사후 수정 교정이 자동으로 쌓이고, 여러 앱에서 반복되면 `공용`으로 승격됩니다.
- **GitHub Releases 자동 업데이트 확인**: 실행 시 새 릴리즈를 조용히 확인하고, 업데이트가 있으면 원클릭 `.dmg` 다운로드를 안내합니다.

---

## 전용 온디바이스 모델 · `Idiolect-ASR 0.6B Global (v0.6)`

[`lCREEl/idiolect-asr-0.6b-global-v0.6-8bit`](https://huggingface.co/lCREEl/idiolect-asr-0.6b-global-v0.6-8bit) (`960 MB`, 8-bit MLX)은 **총 23,822건의 실제 원어민 육성 및 합성 데이터(LoRA `r=24`, frozen `audio_tower`, 파형 증강)**로 **한국어·영어·일본어·중국어**를 단일 모델 1개에 통합 파인튜닝한 오픈 모델입니다. 앱에서 언어를 바꿔도 추가 다운로드가 필요 없습니다.

| 미학습(Held-Out) 평가 항목 | 베이스라인 (`Qwen3-ASR 0.6B`) | **`Idiolect-ASR Global v0.6`** |
| :--- | :---: | :---: |
| **한국어 실제 육성 (`KsponSpeech` / `Zeroth` / `FLEURS`)** | `0.2740` / `0.0295` / `0.0381` | **`0.1536` (-44%) / `0.0234` / `0.0400`** |
| **한영 `vocab=` & 오답 힌트 방어 (Hard-Neg)** | 영문 `30%` · 오답방어 `83.3%` | **영문 `100%` · 다중 `100%` · 오답방어 `91.7%`** |
| **2턴 직전 발화 문맥 (`ctx=`)** | `0.1254` | **`0.0000` (`5/5`, 100%)** |
| **영어 실제 육성 (`DisfluencySpeech` / `FLEURS`)** | `0.1457` (추임새 `55%`) / `0.0541` | **`0.0456` / `0.0398` (-26%)** |
| **일본어 / 중국어 실제 육성 (`FLEURS`) & `vocab=`** | JA `0.1091` · ZH `0.0676` | **JA `0.0755` (`100%`) · ZH `0.0473` (`100%`)** |

<p align="center">
  <img src="assets/readme/ablation-benchmark-ko.svg" alt="Idiolect 3단계 파이프라인 실측 비교 (순정 ASR vs v0.6 단독 vs 전체 파이프라인)" width="100%" />
</p>

<p align="center">
  <img src="assets/readme/personalization-loop-ko.svg" alt="Idiolect 4-Layer 무음 개인화 적응 엔진" width="100%" />
</p>

- **2-모드 선택**: 별도 다운로드 없는 **`0 MB` Apple 온디바이스 기본 모드**와 **`~960 MB` Idiolect-ASR 0.6B Global v0.6 (MLX)** 고급 모드(`ctx=` 2턴 문맥·메신저 `style=casual`·반복 루프 안전장치 포함)를 자유롭게 전환할 수 있습니다.
- **발음 RAG · 시간축 NMS (`<0.5ms`)**: **수정 발화와 안 고친 정상 발화 모두**에서 `audio_tower`의 0.5초 발음 벡터를 추가 연산 없이 추출해 무제한 외부 메모리에 축적합니다(`0700`/`0600`). 추론 직전 시간 구간별 1등(NMS)으로 현재 앱·언어에 맞는 표기(`Docker` vs `도커` vs `ドッカー`)를 룰베이스 없이 자동 선택하며, 홈 화면의 **발음 맵(포커스 레이더)**으로 내 발음 이웃을 직접 탐색할 수 있습니다.
- **End-to-End 오디오+디코더 Personal LoRA (`r=4`)**: `audio_tower.layers[-2:] + proj1/2` (`228 KB`)과 Qwen3 디코더(`4.5 MB`)를 확정 교정(`autoApplied`, 토큰 LCS 다중 수정 분리·공백 무시 발음 구제)과 정상 발화 2:1 비율로 함께 학습해 내 목소리·발음·문장 습관 전체에 자연스럽게 적응합니다.

---

## 오디오 & 프라이버시 설계

<p align="center">
  <img src="assets/readme/pipeline-diagram-ko.svg" alt="Idiolect 100% 온디바이스 실시간 음성 파이프라인" width="100%" />
</p>

- **제로-컨피그 자동 배경 소음 억제 (Rust DSP)**: 조용한 방(`<-47 dBFS`)에서는 **무손실 바이패스**, 에어컨·팬·카페 잡음이 감지되면 **80Hz 하이패스 + 적응형 Wiener 억제**를 자동으로 켭니다.
- **블루투스 A2DP 스테레오 음질 보호**: 순수 CoreAudio HAL로 내장 마이크만 수음해 블루투스 이어폰이 모노(HFP)로 떨어지지 않습니다.
- **실시간 스피커 에코 제거 (AEC)**: 내장 스피커로 유튜브·음악을 틀어둔 채 말해도 스피커 소리만 제거합니다.
- **100% 로컬 전용**: 외부 서버 전송 0건. 모든 개인화 데이터는 로컬 SQLite(`0600`)에만 보관되며, Personal LoRA 학습 시에도 원본 음성은 메모리에서 즉시 폐기됩니다.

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

cargo test --workspace            # Rust 코어 테스트 (24개)
./scripts/build_app.sh            # dist/Idiolect.app 빌드
./scripts/build_dmg.sh            # dist/Idiolect-macos-arm64.dmg 패키징
open dist/Idiolect.app
```

---

## 문서 & 라이선스

- [공식 웹사이트](https://cree1116.github.io/idiolect/) · [공식 문서](https://cree1116.github.io/idiolect/docs/) · [Hugging Face 모델 (`Global v0.5`)](https://huggingface.co/lCREEl/idiolect-asr-0.6b-global-v0.5-8bit)
- [CHANGELOG.md](CHANGELOG.md) · [CONTRIBUTING.md](CONTRIBUTING.md) · [SECURITY.md](SECURITY.md)
- MIT License — 자세한 내용은 [LICENSE](LICENSE)를 참고하세요.
