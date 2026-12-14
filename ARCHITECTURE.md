# Idiolect (개인어) — 아키텍처 명세서

**Idiolect**는 macOS Apple Silicon용 100% 로컬 우선 Push-to-Talk(PTT) 개인화 음성 입력기이자, OS 독립 순수 NumPy Audio RAG 라이브러리(`packages/idiolect`)입니다.  
네이티브 Swift 6 셸, 외부 크레이트 0개의 Rust 코어(`crates/idiolect-core`), 순수 NumPy 개인화 코어(`packages/idiolect`), 그리고 로컬 MLX 추론 데몬(`scripts/idiolect_asr_daemon.py`)의 4계층으로 구성됩니다.

<p align="center">
  <img src="assets/readme/architecture-figure-ko.svg" alt="Idiolect 전체 아키텍처 구조도 (Figure 1)" width="100%" />
</p>

> 영문 다이어그램: [`assets/readme/architecture-figure.svg`](assets/readme/architecture-figure.svg) · 공식 웹 문서: [`site/docs/index.html`](https://cree1116.github.io/idiolect/docs/)

---

## 1. 전체 시스템 레이어 아키텍처

```text
+-----------------------------------------------------------------------------+
|  1. Swift 6 macOS Native Shell (Sources/IdiolectApp)                        |
|  - HotkeyManager       : CGEventTap PTT + 140ms 단축키 가드 + Esc 취소       |
|  - AudioCaptureService : CoreAudio HAL 내장 마이크 수음 (Bluetooth A2DP 보호)|
|                          + 250ms 프리롤 링버퍼 + 실시간 스피커 AEC 루프백     |
|  - OriginTargetAnchor  : 발화 시작 PID / BundleID / AXUIElement / CFRange   |
|                          (Electron/Chromium 3-Tier AX 텍스트 추출)           |
|  - TextInjector        : 1순위 AX 직접 주입 -> 2순위 다중 UTI 클립보드 복원   |
|  - PostEditWatcher     : 입력 후 20s 120ms 폴링 + NBSP/ZWSP 정규화 범위 추적 |
|  - FloatingHUDPanel    : 미니멀 블랙 노치 HUD NSPanel (.nonactivatingPanel)  |
|  - IdiolectStudioView  : 홈, 내 단어, 목소리 적응(실시간 진행률), 엔진 설정   |
+----------------------------+------------------------------+-----------------+
                             | C ABI (idiolect_core.h)      | Loopback HTTP
                             v (127.0.0.1:18432)            v
+-----------------------------------------+  +--------------------------------+
| 2. Rust Core (crates/idiolect-core)     |  | 3. Local MLX Daemon            |
| (zero external crates, 26 unit tests)   |  | (scripts/idiolect_asr_daemon)  |
| - denoise.rs    : 무음 자동 바이패스 +   |  | - ThreadPoolExecutor(1) MLX    |
|                   80Hz HPF + Wiener     |  |   스레드 고정 + lock-free /health|
| - aec.rs        : 스피커 에코 제거       |  | - Idiolect-ASR 0.6B Global v0.6|
| - cadence.rs    : 긴 무음 압축 + EWMA   |  |   (8-bit MLX, KO/EN/JA/ZH)     |
| - phonetic.rs   : 자모 분해 + 영한 음차  |  | - Audio RAG V5+ (packages/     |
| - codeswitch.rs : 조사 보존형 사전 치환  |  |   idiolect 순수 NumPy, <1ms)   |
| - polish.rs     : 기본(Apple) 엔진 전용  |  |   · Qwen Two-Tower v0.3 (0.71MB|
|                   최소 정제 (MLX 바이패스)|  |     멀티스케일 4/6/9 + Z-Score) |
| - learning.rs   : 사후 수정 diff +      |  |   · Pull + Contrastive Push    |
|                   Anti-Poisoning 분류기 |  |   · 가변 슬라이싱 + K=3 K-Means|
| - storage.rs    : 내장 libsqlite3 (0600)|  |   · Online FM/rank_w + Rescue  |
+-----------------------------------------+  | - 18-Layer Audio-Tower LN-Only |
                                             |   발음 적응 (132KB, ~8초,       |
                                             |   LLM 디코더 100% 동결)        |
                                             +--------------------------------+
```

---

## 2. 엔진별 처리 파이프라인 (2-Mode)

### A. Idiolect-ASR 0.6B Global v0.6 (MLX, 권장)
1. **녹음 중 (Live Draft)**: `AppleOnDeviceSpeechEngine`이 추가 메모리 부담 없이 노치 HUD 실시간 자막과 1차 음소 라우팅 힌트(`liveDraft`)를 제공합니다.
2. **키를 뗀 직후 (Final Pass, ~150ms)**:
   - Rust DSP(`denoise` → `aec` → `cadence` 긴 무음 압축)를 통과한 16kHz PCM을 로컬 MLX 데몬(`/transcribe`)으로 전송합니다.
   - 데몬이 `audio_tower` 특징 벡터에서 **Audio RAG V5** (`Qwen Two-Tower` + `Clean Acoustic RAG` + `Confirmed-Only Phonetic NMS` + `Online Wide+FM Reranker`)로 최대 8개의 핵심 용어(`vocab=`)를 `<1ms` 안에 선별합니다.
   - `Idiolect-ASR v0.6` (`mode=clean | style=casual | vocab=... | ctx=직전문장`)이 1-Pass로 최종 문장을 생성합니다.
   - **Rust 텍스트 리파인(`polish.rs`)은 바이패스**하고(`polishEnabled: false`), 모델 출력과 명시적 개인 사전 치환만 적용해 커서에 주입합니다.

### B. Apple 온디바이스 기본 엔진 (`0 MB`)
- 별도 모델 다운로드 없이 `SFSpeechRecognizer` + `ContinuousPauseStitcher`로 받아쓰기를 수행하고, Rust `polish.rs`(순수 망설임 소리·사용자 등록 필러 제거, 개인 사전 치환, 앱별 기본 구두점)를 적용합니다.

---

## 3. Audio RAG V5 & 18층 Audio-Tower LayerNorm 공동 적응

### Audio RAG V5+ (`packages/idiolect`, 순수 NumPy)
1. **Qwen `audio_tower` Two-Tower `v0.3` (`qwen_two_tower_v0.3.npz`, `0.71 MB`)**:
   - Qwen `audio_tower` 1024차원 **멀티스케일 윈도우(`win=4/6/9`, ~0.32s / 0.48s / 0.72s)**와 공용 음소(UPA) 임베딩을 4,689개 음소 하드 네거티브 InfoNCE로 정렬한 초경량 2-Tower 모델입니다.
   - 고정 임계값 대신 후보군 분포 기반 **Z-Score 피크 가드**로 `<0.5ms` 만에 유력 후보(최대 4개)를 선별합니다 (`real_self_v1` 88-way Zero-Shot Top-1 `12.9% → 32.3%`, Top-4 `67.7%`).
2. **Count-Adaptive Positive Pull + Contrastive Push + 탄성 앵커**:
   - **Positive Pull**: 교정·확정 시 고정 `0.55/0.45` EMA 대신 관측 횟수 기반 Empirical Bayes 수축(`obs_w / (1 + n)`)으로 1-shot은 빠르게, 다회 관측은 안정적으로 수렴합니다.
   - **Contrastive Push**: 사용자가 `"팀호 → 티모"`를 교정하면 오인식 단어(`misheard_term`)의 프로토타입을 해당 오디오 윈도우에서 `beta = 0.25 / (1 + 0.5 * confirm)`만큼 밀어내며, `OnlineFMReranker` 네거티브 1-step을 함께 적용합니다.
   - **Zero Hard-Drop & 탄성 앵커**: 하드 컷오프로 개인화 샘플을 버리지 않고 100% 수용하되, 원래 표준 음소 임베딩으로의 약한 탄성 앵커(`+ 0.08 * std_v`)를 유지해 300발화 이상 장기 사용에서도 드리프트를 방지합니다.
3. **가변 음절 슬라이싱 + Zero Hard-Drop `K=3` K-Means Acoustic RAG**:
   - 고정 0.48초 1/N 균등 배분 대신, `extract_term_audio_vector()`가 문장 내 단어 위치 비율과 추정 음절 길이에 맞는 구간만 잘라내 저장합니다(순수 한글 2글자 이상 교정어 포함).
   - 단어당 최대 `K=3`개 다중 발음 클러스터를 유지하며, 4개 이상 쌓이면 아웃라이어 삭제 없이 가장 가까운 두 클러스터만 가중 병합(`consolidate()`)합니다.
4. **Online Wide+FM Reranker + 자동 조절 `rank_w` + 오디오·음소 이중 검증 Post-Rescue**:
   - `OnlineFMReranker`와 온라인 로지스틱 가중치 `rank_w`(`[w_vocab, w_audio, w_fm, w_hist]`)가 매 발화 피드백으로 자동 최적화됩니다.
   - 디코더가 `vocab=` 힌트를 놓친 희귀어라도, **실제 오디오 매칭(`audio_hits`) + 음소 유사도(`>= 0.72`)** 이중 검증을 통과하면 안전하게 구제합니다(일반 한국어 오탐 `0건`).

### 18층 Audio-Tower LayerNorm-Only 발음 적응 & Joint Co-Adaptation (`personal_audio_ln.safetensors`, `132 KB`)
- 기존 28층 LLM 디코더 LoRA 방식이 소수 문장에 과적합되어 한영 혼용(`mix`)과 전문용어 능력을 해치던 문제를 해결하기 위해, **28층 LLM 디코더는 100% 동결**하고 **`audio_tower` 전체 18개 레이어의 LayerNorm(`66,304` 파라미터 = `132 KB`)**만 학습합니다.
- 학습 시 매번 원본 LayerNorm 가중치에서 시작해 누적 드리프트를 방지하며, **Audio-Feature L2 Anchor (`L = L_CE + λ·‖af − af₀‖₂²`, `λ=2.0`, `lr=1.5e-4`, `3 epochs`, `~8초`)**로 다른 화자 및 일반 문장 회귀를 원천 차단합니다.
- **Joint Co-Adaptation + Self-Verify Rollback Gate (`AudioRAGPipeline.refine_from_history`)**: 18층 LayerNorm 학습 직후 새 `audio_tower`로 누적 샘플의 `af'`를 재계산해 Two-Tower 프로토타입(Pull/Push), Wide+FM, AcousticRAG(`consolidate()`)를 `<0.3초` 안에 함께 재동기화하며, 리플레이 후 평균 정렬 마진이 `0.02` 이상 악화되면 프로토타입을 이전 안전 스냅샷으로 자동 롤백합니다.
- 원본 PCM 오디오는 디스크에 절대 저장하지 않으며, 전단 Conv 출력(`h0`)과 기준 음향 특징(`af0`)만 `0600` 권한으로 저장합니다.

---

## 4. 입력 제어, 원위치 주입 & 사후 수정 감지

1. **단축키 비간섭 상태머신 (`HotkeyManager`)**:
   - `CGEvent.tapCreate(..., .listenOnly)` + `140ms` 조합키 가드 + `250ms` 오디오 프리롤 링버퍼로 단축키(`⌥+←`, `⌥+⌫` 등) 간섭 0%와 첫 음절 보존을 동시에 달성합니다.
2. **원위치 주입 (`OriginTargetAnchor` + `TextInjector`)**:
   - PTT 시작 시점의 `PID`, `bundleId`, `AXUIElement`, `CFRange`를 고정합니다.
   - 1순위는 클립보드 무접촉 AX 직접 주입, 2순위는 모든 `NSPasteboardItem`/UTI 바이트를 백업·복원하는 트랜잭션 붙여넣기입니다.
3. **사후 수정 감지 (`PostEditWatcher`) & Anti-Poisoning (`learning.rs`)**:
   - 입력 후 20초간 `120ms` 주기로 포커스된 필드를 관찰합니다. Electron/Chromium 리치 에디터(Lexical/ProseMirror 등) 대응을 위해 3-Tier AX 텍스트 수집(`kAXValue` → `kAXStringForRange` → 재귀 `AXStaticText`)과 NBSP/ZWSP 정규화 범위 탐색을 사용합니다.
   - AX baseline 확보에 실패한 경우에는 오답을 정답(`positive`)으로 오염시키지 않고 안전하게 스킵합니다.
   - 수정이 감지되면 `learning.rs`가 자모·영한 음차 유사도로 오타 교정(`AutoApplied`)과 의도 변경(`RejectedThoughtChange`, 예: `"화요일"` → `"목요일"`)을 분리합니다.

---

## 5. 정식 벤치마크 하네스 (`bench/`)

모든 하네스·발음 적응 개선은 [`bench/run.py`](bench/run.py)와 [`bench/compare.py`](bench/compare.py)로 **본인 녹음(`real_self_v1.jsonl`)**과 **공개 데이터(`public_v0.jsonl`)** 양쪽에서 통계적 회귀 여부를 검증한 뒤 앱에 통합합니다.

| 벤치마크 (`real_self_v1` n=265 · `public_v0` n=260) | Handy (`Whisper-v3-Turbo`, 1.61GB) | Idiolect 기존 (`QwenV06Routed`) | **Idiolect V5 + Co-Adaptation (0.96GB)** |
| :--- | :---: | :---: | :---: |
| `clean.mer` (`real_self_v1`) | `0.4141` (추임새 `41.7%`) | `0.2929` | **`0.0909` (추임새 `0%`, -78%)** |
| `mix.latin_term_recall` (`real_self_v1` / `public_v0`) | `6.5%` / `8.0%` | `67.7%` / `80.0%` | **`83.9%` / `84.0%`** |
| `term.b_wer` (`real_self_v1` / `public_v0`) | `0.9355` / `0.7174` | `0.3226` / `0.1957` | **`0.1613` / `0.1739`** |
| `learn.recall_post` (`real_self_v1`) | `6.3%` *(학습 불가)* | `75.0%` | **`87.5%`** |
| `retrieval.recall` (`real_self_v1`) | — | `87.1%` | **`90.3%`** |
| `pron_k30` (유성 22문장 CER) | `0.0627` *(고정)* | `0.0627` | **`0.0396` (-36.8%)** |
| `speed.p50_ms` (`real_self_v1` / `public_v0`) | `545.4ms` / `610.8ms` | `133.4ms` / `166.2ms` | **`158.0ms` / `195.2ms` (3.1–3.5×)** |
