<div align="center">

<img width="112" alt="Idiolect" src="assets/AppIcon.svg" />

# Idiolect

**Voice typing for Mac that gets more accurate the more you use it.**

100% local, free, and open-source. Quietly adapts to your words and pronunciation on your Mac.

[![Download](https://img.shields.io/badge/Download_for_Mac-1d1d1f?style=for-the-badge&logo=apple&logoColor=white)](https://github.com/CREE1116/idiolect/releases/latest/download/Idiolect-macos-arm64.dmg)
[![Homebrew](https://img.shields.io/badge/Homebrew-FBB040?style=for-the-badge&logo=homebrew&logoColor=white)](#homebrew)

[![Website](https://img.shields.io/badge/Website-cree1116.github.io/idiolect-15803D)](https://cree1116.github.io/idiolect/)
[![PyPI](https://img.shields.io/pypi/v/idiolect-core?label=idiolect-core&color=0071e3)](https://pypi.org/project/idiolect-core/)
[![License](https://img.shields.io/badge/License-MIT-6e6e73)](LICENSE)
[![CI](https://github.com/CREE1116/idiolect/actions/workflows/ci.yml/badge.svg)](https://github.com/CREE1116/idiolect/actions/workflows/ci.yml)

<b>English</b> · <a href="README.ko.md">한국어</a> &nbsp;|&nbsp;
<a href="https://cree1116.github.io/idiolect/">Website</a> ·
<a href="#install">Install</a> ·
<a href="#for-developers--researchers">Benchmarks & Architecture</a>

</div>

<p align="center">
  <img src="assets/readme/demo.gif" alt="Idiolect Dynamic Notch HUD & 1-Pass Refinement Demo" width="100%" />
</p>

---

## Why Idiolect?

- **Fix a typo once, remembered next time**: Edit a misheard name, tool, or jargon once right after dictation—no popups, no manual dictionary setup. Idiolect saves it silently and nails it next time.
- **Adapts to your voice on-device**: As your corrections accumulate, Idiolect adapts to your pronunciation and accent locally on Apple Silicon so accuracy keeps improving.
- **Clean dictation in any app**: Hold Right `Option` and speak naturally—strips spoken fillers and formats your saved terms, numbers, and units right at your cursor.
- **4 languages, zero re-downloads**: Switch between **English, Korean, Japanese, and Chinese** anytime inside the app.
- **No subscriptions, no cloud**: 100% offline on your Mac with zero audio uploads or telemetry.

## See it in action

| What you say | What Idiolect types |
| :--- | :--- |
| `"uh... let's deploy five twelve megabytes to Supabase"` | `Let's deploy 512MB to Supabase.` |
| `"어... 수파베이스로 오백십이 메가바이트 배포할게요"` | `Supabase로 512MB 배포할게요.` |
| *(You fix `"Superbase"` → `"Supabase"` once after dictation)* | Automatically picks `Supabase` next time |
| *(You change `"Tuesday"` → `"Thursday"`)* | Ignored automatically so your vocabulary stays clean |

## Idiolect Studio

<p align="center">
  <img src="assets/readme/studio-preview.png" alt="Idiolect Studio Home & Recent Dictations" width="100%" />
</p>

- **Recent Dictations**: Scrollable history with one-click copy and inline correction learning.
- **My Words**: One clean per-app & global word list without cluttered tabs.
- **Voice Adaptation**: One-click on-device adaptation to your voice and pronunciation (with our quiet dog mascot showing status along the way).

## Built for everyday Mac life

- **AirPods stay crystal clear**: Uses your Mac's built-in mic so Bluetooth headphones never drop to muffled mono audio while dictating.
- **Talk over music or YouTube**: Real-time speaker echo cancellation filters out your Mac's audio and hears only you.
- **Works in noisy cafés**: Bit-exact bypass in quiet rooms; automatically reduces fan or café noise only when needed.
- **Instant start, optional AI upgrade**: Works out of the box with zero downloads (`0 MB` Apple on-device mode), or enable the custom `~960 MB` on-device AI model in one click inside the app.

---

## Install

> Requires macOS 15 (Sequoia)+ on Apple Silicon (M1/M2/M3/M4)

### Direct Download (Recommended)

1. Download [**`Idiolect-macos-arm64.dmg`**](https://github.com/CREE1116/idiolect/releases/latest/download/Idiolect-macos-arm64.dmg) and drag `Idiolect.app` into **Applications**.
2. Since this is an ad-hoc signed open-source build, on first launch **right-click → Open** once.
   - If the Open option doesn't appear, run `xattr -cr /Applications/Idiolect.app` once in Terminal.

### Homebrew

```sh
brew tap CREE1116/idiolect https://github.com/CREE1116/idiolect
brew install --cask idiolect
```

### Quick Start

1. Open `Idiolect` and grant Microphone & Accessibility permissions.
2. Hold Right **`Option`** in any app and speak naturally.

---

## For Developers & Researchers

Idiolect is powered by our open on-device model ([`Idiolect-ASR Global v0.8`](https://huggingface.co/lCREEl/idiolect-asr-0.6b-global-v0.8-8bit), `0.96 GB`), our **zero-dependency Rust personalization core** (`crates/idiolect-core`, `6.1 MB` peak RSS), and our research Python library ([`idiolect-core`](https://pypi.org/project/idiolect-core/)). Compared to a local `Whisper Large-v3-Turbo` baseline (`1.61 GB`), Idiolect is **3.5× faster (`158ms` vs `545ms`)** with **13× higher 1-shot bilingual term recall (`83.9%` vs `6.5%` on `real_self_v1/vocab`)**.

<details>
<summary><b>📊 Full Benchmarks (Held-Out & Personalization Harness)</b></summary>

### 1. Model Upgrade (`Idiolect-ASR Global v0.8` vs `v0.6` on `real_self_v1`)

[`lCREEl/idiolect-asr-0.6b-global-v0.8-8bit`](https://huggingface.co/lCREEl/idiolect-asr-0.6b-global-v0.8-8bit) (`960 MB`, 8-bit MLX) is a warm-start precision SFT model fine-tuned on **26,743 high-SNR samples** across **KO, EN, JA, and ZH** (pure `mode=clean` focus, zero repetition loops).

| Benchmark (`real_self_v1` Korean Voice + Harness) | `Idiolect-ASR v0.6-8bit` | **`Idiolect-ASR v0.8-8bit`** |
| :--- | :---: | :---: |
| **`vocab=` Oracle + 2 Distractors (TermRecall / MER)** | `71.0%` (`22/31`) / `18.52%` | **`77.4%` (`24/31`, +6.4%p) / `16.98%`** |
| **Two-Tower v0.3 Zero-Shot Model-Only (CopyRate / MER)** | `77.8%` (`14/18`) / `30.43%` | **`83.3%` (`15/18`, +5.5%p) / `28.60%`** |
| **Two-Tower v0.3 + Post-Rescue Full Stack (Recall / MER)** | `54.8%` (`17/31`) / `25.10%` | **`58.1%` (`18/31`, 100% hint recovery) / `23.27%`** |
| **`mode=clean` Disfluency Refinement (MER)** | `30.91%` | **`27.20%` (-3.71%p)** |
| **Distractor Rejection (3 random tech terms on clean KO)** | `FP 0/12` / MER `43.13%` | **`FP 0/12` / MER `37.57%` (-5.56%p)** |
| **Decoder Stability (`pron_k0`, 45 utts)** | `25.76%` (`3` loops) | **`25.97%` (`0` loops)** |
| **Held-Out Noisy/Fast KO (`ko_noisy_fast_eval`)** | `0.5829` | **`0.4054` (-17.8%p)** |

### 2. Native Rust Harness vs Python Harness (`crates/idiolect-core`)

Porting the personalization harness (`Two-Tower v0.3` direct `.npz` loader, `AcousticRAG K=3`, `OnlineFM`, Pull/Push, Post-Rescue) to zero-dependency Rust (`0` external crates):

| Operation (`N=200` terms, `T=36`, Apple Silicon) | Python + NumPy | **Rust Native (`-O`)** | Speedup / Savings |
| :--- | :---: | :---: | :---: |
| **`qwen_two_tower_v0.3.npz` Load** | `5.02 ms` | **`1.22 ms`** | **4.1× faster** |
| **Multiscale Retrieve + OnlineFM** | `1.230 ms` *(TT only)* | **`1.185 ms`** *(TT + FM)* | **Lower latency** |
| **Audio-Verified Post-Rescue** | `2.040 ms` | **`0.038 ms`** | **53.7× faster** |
| **Process Peak RSS Memory** | `37.0 MB` | **`6.06 MB`** | **6.1× less RAM** |

> **Architecture Status**: Since stable `v0.6.0`, Idiolect runs with no Python runtime. C++20 MLX Metal GPU inference (`~61ms` model load, `~80–95ms` transcription) and the zero-dependency Rust personalization harness (`crates/idiolect-core`, Swift FFI) run together in a single app process, and filler removal hot-swaps a bundled Verbatim LoRA (`4.6 MB`) in `< 5ms` for Clean ↔ Verbatim.

### 3. End-to-End Personalization Harness (`real_self_v1` 1-Shot & `public_v0`, [`bench/run.py`](bench/README.md))

| Metric | Handy (`Whisper-v3-Turbo`, 1.61GB) | Idiolect Prev (`QwenV06Routed`) | **Idiolect Now (`Audio RAG V5`, 0.96GB)** |
| :--- | :---: | :---: | :---: |
| **Personal · Spoken Cleanup (`clean.mer`)** | `0.4141` (`41.7%` filler) | `0.2929` | **`0.0909` (`0%` filler, -78% vs Handy)** |
| **Personal · Code-Switch Recall (`mix.latin_term_recall`)** | `6.5%` | `67.7%` | **`83.9%` (13× vs Handy)** |
| **Personal · Biased Term Error (`term.b_wer`)** | `0.9355` | `0.3226` | **`0.1613` (-83% vs Handy, -50% vs Prev)** |
| **Personal · Post-Correction Recall (`learn.recall_post`)** | `6.3%` *(no learning)* | `75.0%` | **`87.5%`** |
| **Personal · Pronunciation Adaptation (`pron_k30`, voiced)** | `0.0627` *(static)* | `0.0627` | **`0.0396` (-36.8%)** |
| **Personal · Latency (`p50_ms`)** | `545.4ms` | `133.4ms` | **`158.0ms` (3.5× faster)** |
| **Public (`public_v0`, n=260) · `mix.latin_term_recall`** | `8.0%` | `80.0%` | **`84.0%` (10.5× vs Handy)** |
| **Public (`public_v0`, n=260) · `term.b_wer` / `u_wer`** | `0.7174` / `0.4359` | `0.1957` / `0.3095` | **`0.1739` / `0.1740`** |
| **Public (`public_v0`, n=260) · Latency (`p50_ms`)** | `610.8ms` | `166.2ms` | **`195.2ms` (3.1× faster)** |

</details>

<details>
<summary><b>🧠 How It Works (Architecture · Audio RAG V5 · Audio Pipeline)</b></summary>

<p align="center">
  <img src="assets/readme/architecture-figure.svg" alt="Idiolect Architecture Diagram" width="100%" />
</p>

- **1. Clean Audio + Voice Alignment**: Rust DSP runs speaker echo cancellation (AEC), adaptive background noise suppression, and silence compression; then the personalized 18-layer `audio_tower` LayerNorm (`personal_audio_ln`) aligns your accent and mic characteristics into normalized acoustic features (`[T, 1024]`).
- **2. Sub-millisecond Audio + Vocabulary Hint Retrieval (`<1ms`)**: Queries both the multiscale (`4/6/9`) `Two-Tower v0.3` + Z-score peak guard (with count-adaptive Pull, Contrastive Push, and elastic standard-phoneme tether) and syllable-aligned variable-slice AcousticRAG (Zero Hard-Drop `K=3` online K-means), then ranks candidates via `OnlineFMReranker`, auto-tuned `rank_w`, and phonetic NMS.
- **3. Guided Decoding + Dual-Verified Post-Rescue**: `Idiolect-ASR 0.6B` decodes with `mode=clean | vocab=...`, followed by audio-phonetic Post-Rescue (`0` false positives on clean Korean) for rare terms missed by the decoder and Rust per-app styling/replacements.
- **4. Silent Post-Edit Learning Loop**: `PostEditWatcher` watches the input field for ~20s after injection (with 25s PCM retention and 2-level nested rich-editor AX reading); when you fix a misrecognition, it updates your replacement dictionary, variable-slice AcousticRAG, Two-Tower Pull/Push prototypes, and online reranker immediately. Once enough samples accumulate, background Audio-Tower LayerNorm training runs with Joint Co-Adaptation, `K=3` consolidation, and a Self-Verify rollback gate.

<p align="center">
  <img src="assets/readme/pipeline-diagram.svg" alt="Idiolect End-to-End Local Voice Pipeline" width="100%" />
</p>

- **Zero-Config Rust DSP**: Bit-exact bypass in quiet rooms (`<-47 dBFS`); automatically enables an 80Hz high-pass filter + adaptive Wiener suppressor when background noise rises.
- **CoreAudio HAL + AEC**: Captures from the built-in mic to preserve Bluetooth A2DP stereo output, with real-time speaker echo cancellation.
- **Local-First Storage**: All personalization stays in local SQLite (`0600`) and restricted directories (`0700`/`0600`); raw PCM audio is discarded immediately.

</details>

<details>
<summary><b>🛠 Build from Source</b></summary>

> Requirements: macOS 15+ (Apple Silicon), Xcode Command Line Tools (`swift` 6.0+), Rust (`cargo`)

```sh
git clone https://github.com/CREE1116/idiolect.git
cd idiolect

cargo test --workspace            # 31 zero-dependency Rust unit tests (DSP + Harness)
./scripts/build_app.sh            # Build dist/Idiolect.app
./scripts/build_dmg.sh            # Package dist/Idiolect-macos-arm64.dmg
open dist/Idiolect.app
```

</details>

---

## Links & License

- [Architecture](ARCHITECTURE.md) · [Benchmark Harness](bench/README.md) · [Core Library (`packages/idiolect`)](packages/idiolect/README.md) · [Hugging Face Model (`Global v0.8`)](https://huggingface.co/lCREEl/idiolect-asr-0.6b-global-v0.8-8bit)
- [CHANGELOG.md](CHANGELOG.md) · [CONTRIBUTING.md](CONTRIBUTING.md) · [SECURITY.md](SECURITY.md) · [MIT License](LICENSE)
