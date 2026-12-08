<div align="center">
  <img src="assets/AppIcon.svg" width="84" height="84" alt="Idiolect" />
  <h1>Idiolect</h1>
  <p><b>Fast Local Transcription Engine & Personalized Audio RAG — shipped as a macOS App and a Python Core Library.</b></p>
  <p>100% Local · Apple Silicon 1-Pass MLX 0.6B Global (<code>v0.6</code> · KO/EN/JA/ZH) · <code>idiolect</code> Audio RAG Library · Zero-dependency Rust Core</p>

  <p>
    <a href="https://github.com/CREE1116/idiolect/releases/latest/download/Idiolect-macos-arm64.dmg"><img src="https://img.shields.io/badge/Download-macOS%20.dmg-141413?style=flat-square" alt="Download DMG" /></a>
    <a href="https://pypi.org/project/idiolect-core/"><img src="https://img.shields.io/pypi/v/idiolect-core?label=PyPI%20idiolect-core&style=flat-square&color=2563EB" alt="PyPI idiolect-core" /></a>
    <a href="https://huggingface.co/lCREEl/idiolect-asr-0.6b-global-v0.6-8bit"><img src="https://img.shields.io/badge/Hugging%20Face-Idiolect--ASR%20Global%20v0.6-15803D?style=flat-square" alt="Hugging Face Model" /></a>
    <a href="https://cree1116.github.io/idiolect/"><img src="https://img.shields.io/badge/Website%20%26%20Docs-Live-5C5B55?style=flat-square" alt="Website" /></a>
    <a href="https://github.com/CREE1116/idiolect/actions/workflows/ci.yml"><img src="https://github.com/CREE1116/idiolect/actions/workflows/ci.yml/badge.svg" alt="CI" /></a>
    <img src="https://img.shields.io/badge/License-MIT-5C5B55?style=flat-square" alt="MIT License" />
  </p>

  <p>
    <b>English</b> · <a href="README.ko.md">한국어</a> &nbsp;|&nbsp;
    <a href="ARCHITECTURE.md"><b>Architecture</b></a> ·
    <a href="bench/README.md"><b>Benchmark</b></a> ·
    <a href="#install"><b>Install</b></a> ·
    <a href="https://huggingface.co/lCREEl/idiolect-asr-0.6b-global-v0.6-8bit"><b>MLX Model Card</b></a>
  </p>
</div>

<p align="center">
  <img src="assets/readme/demo.gif" alt="Idiolect Dynamic Notch HUD & 1-Pass Refinement Demo" width="100%" />
</p>

---

## Why Idiolect?

Hold **Right `Option`** and speak naturally in any macOS app. Idiolect strips spoken fillers, handles bilingual code-switching and numbers/units in a **single pass**, and quietly learns your vocabulary, corrections, and pronunciation—entirely on your Mac.

| What you say | What Idiolect types | How it works |
| :--- | :--- | :--- |
| `"uh... let's deploy five twelve megabytes to Supabase"` | `Let's deploy 512MB to Supabase.` | 1-Pass filler cleanup + Audio RAG biasing + number/unit ITN |
| `"어... 수파베이스로 오백십이 메가바이트 배포할게요"` | `Supabase로 512MB 배포할게요.` | Bilingual Ko-En code-switching + particle preservation |
| *(You fix `"Superbase"` → `"Supabase"` right after dictation)* | Automatically picks `Supabase` next time | 1-Shot Accent EMA + Confirmed-Only Phonetic NMS |
| *(You fix a misheard pronunciation)* | Adapts to your voice without hurting other languages | 18-Layer Audio-Tower LayerNorm-Only + L2 Anchor (`132 KB`) |

---

## Idiolect Studio

<p align="center">
  <img src="assets/readme/studio-preview.png" alt="Idiolect Studio Home & Recent Dictations" width="100%" />
</p>

- **Home**: Interactive dog companion (click to pet · reacts to live mic & local adaptation) + scrollable **Recent Dictations** with one-click copy and inline correction learning.
- **My Words**: One unified per-app & global word list—no cluttered tabs or technical jargon. Frequently used terms and post-edit corrections accumulate automatically and promote to Global when repeated across apps.
- **Voice Adaptation**: Live training progress (`step/total · loss`) and an interactive **Voice Memory Explorer** radial radar for inspecting your Acoustic RAG neighbors.

---

## On-Device Model & Personalization Harness (`v0.6` + `Audio RAG V5`)

[`lCREEl/idiolect-asr-0.6b-global-v0.6-8bit`](https://huggingface.co/lCREEl/idiolect-asr-0.6b-global-v0.6-8bit) (`960 MB`, 8-bit MLX) is a single 1-pass multilingual model fine-tuned on **23,822 real & synthetic samples** across **Korean, English, Japanese, and Chinese** — switch languages in the app with zero re-downloads.

### 1. Model Held-Out Benchmark

| Held-Out Benchmark | Stock `Qwen3-ASR 0.6B` | **`Idiolect-ASR Global v0.6`** |
| :--- | :---: | :---: |
| **KO Real (`KsponSpeech` / `Zeroth` / `FLEURS`)** | `0.2740` / `0.0295` / `0.0381` | **`0.1536` (-44%) / `0.0234` / `0.0400`** |
| **KO↔EN `vocab=` & Hard-Negative Guard** | EN `30%` · Hard-Neg `83.3%` | **EN `100%` · Multi `100%` · Hard-Neg `91.7%`** |
| **2-Turn Context Continuity (`ctx=`)** | `0.1254` | **`0.0000` (`5/5`, 100%)** |
| **EN Real (`DisfluencySpeech` / `FLEURS`)** | `0.1457` (`55%` filler) / `0.0541` | **`0.0456` / `0.0398` (-26%)** |
| **JA / ZH Real (`FLEURS`) & `vocab=`** | JA `0.1091` · ZH `0.0676` | **JA `0.0755` (`100%`) · ZH `0.0473` (`100%`)** |

### 2. End-to-End Personalization Harness Benchmark (`bench/run.py`)

Measured with the reproducible episode harness in [`bench/`](bench/README.md) comparing an open-source local Whisper baseline (**Handy-equivalent `Whisper Large-v3-Turbo`**, `1.61 GB`), Idiolect's previous routed baseline (`QwenV06Routed`), and the current **`Audio RAG V5` + Joint Co-Adaptation** (`0.96 GB`) across both personal recordings (`real_self_v1`, `n=265`) and public generalization datasets (`public_v0`, `n=260`):

| Metric | Handy (`Whisper-v3-Turbo`, 1.61GB) | Idiolect Prev (`QwenV06Routed`) | **Idiolect Now (`Audio RAG V5`, 0.96GB)** |
| :--- | :---: | :---: | :---: |
| **Personal · Spoken Cleanup (`clean.mer`)** | `0.4141` (`41.7%` filler) | `0.2929` | **`0.0909` (`0%` filler, -78% vs Handy)** |
| **Personal · Code-Switch Recall (`mix.latin_term_recall`)** | `6.5%` | `67.7%` | **`83.9%` (13× vs Handy)** |
| **Personal · Biased Term Error (`term.b_wer`)** | `0.9355` | `0.3226` | **`0.1613` (-83% vs Handy, -50% vs Prev)** |
| **Personal · Post-Correction Recall (`learn.recall_post`)** | `6.3%` *(no learning)* | `75.0%` | **`87.5%`** |
| **Personal · Retrieval Recall (`retrieval.recall`)** | — | `87.1%` | **`90.3%`** |
| **Personal · Pronunciation Adaptation (`pron_k30`, voiced)** | `0.0627` *(static)* | `0.0627` | **`0.0396` (-36.8%)** |
| **Personal · Latency (`p50_ms`)** | `545.4ms` | `133.4ms` | **`158.0ms` (3.5× faster)** |
| **Public (`public_v0`, n=260) · `mix.latin_term_recall`** | `8.0%` | `80.0%` | **`84.0%` (10.5× vs Handy)** |
| **Public (`public_v0`, n=260) · `term.b_wer` / `u_wer`** | `0.7174` / `0.4359` | `0.1957` / `0.3095` | **`0.1739` / `0.1740`** |
| **Public (`public_v0`, n=260) · Latency (`p50_ms`)** | `610.8ms` | `166.2ms` | **`195.2ms` (3.1× faster)** |

### 3. Architecture & Personalization Harness

<p align="center">
  <img src="assets/readme/architecture-figure.svg" alt="Idiolect Architecture Diagram (Figure 1)" width="100%" />
</p>

- **2-Mode Engine**: Run immediately with **`0 MB` Apple On-Device mode** (with lightweight Rust post-processing), or enable **`~960 MB` Idiolect-ASR 0.6B Global v0.6 (MLX)** where Apple Speech stays as a zero-cost live draft HUD while Qwen produces the final transcript end-to-end (Rust text polish heuristics are bypassed in MLX mode).
- **Audio RAG V5 (`<1ms`, pure NumPy in [`packages/idiolect`](packages/idiolect/README.md))**:
  - **Qwen `audio_tower` Two-Tower (`0.71 MB`)** + **1-Shot Accent Prototype EMA**: Matches live audio directly against your full vocabulary and shifts confirmed terms toward your own pronunciation vector.
  - **Clean Salient-Only Acoustic RAG**: Stores only salient domain/proper terms (blocking generic verb pollution), cutting mean injected candidates from `8.02 → 2.64`.
  - **Confirmed-Only Phonetic NMS (`>= 0.70`) + Online Wide+FM Reranker**: Suppresses phonetically colliding distractors (`Superbase` vs `Supabase`) once you confirm the right spelling, while ranking candidates (`vocab ≤ 8`) by `(app, prev_context, lang)`.
- **Audio-Tower 18-Layer LayerNorm-Only Pronunciation Adaptation & Joint Co-Adaptation (`132 KB`, `~8s`)**: Keeps the 28-layer LLM decoder **100% frozen** (zero code-switch or RAG forgetting), adapts only the `66K` LayerNorm parameters across all 18 `audio_tower` layers with an **Audio-Feature L2 Anchor** (`L = L_CE + λ·‖af − af₀‖₂²`, `λ=2.0`), and immediately runs `refine_from_history()` so the recommender co-adapts with zero representation drift.

---

## Audio Craft & Privacy

<p align="center">
  <img src="assets/readme/pipeline-diagram.svg" alt="Idiolect End-to-End Local Voice Pipeline" width="100%" />
</p>

- **Zero-Config Auto Background Noise Suppression (Rust DSP)**: Bit-exact bypass in quiet rooms (`<-47 dBFS`); automatically engages an 80Hz high-pass filter + adaptive Wiener suppressor when AC/fan/cafe noise is detected.
- **Bluetooth A2DP Stereo Protection**: Uses pure CoreAudio HAL (`AudioDeviceCreateIOProcIDWithBlock`) on the built-in mic so AirPods / Bluetooth headphones never degrade to mono HFP.
- **Real-Time Speaker Echo Cancellation (AEC)**: Dictate while YouTube or music plays from your Mac's speakers.
- **100% Local-First**: Zero external telemetry or audio uploads. All personalization lives on-device in SQLite (`0600`) and restricted adaptation directories (`0700`/`0600`), storing only `audio_tower` feature tensors and confirmed text while discarding raw PCM audio immediately.

---

## Install

### macOS `.dmg` Direct Download (Recommended)

1. Download the latest [**`Idiolect-macos-arm64.dmg`**](https://github.com/CREE1116/idiolect/releases/latest/download/Idiolect-macos-arm64.dmg) and drag `Idiolect.app` into `Applications`.
2. Since this is an ad-hoc signed open-source build, on first launch right-click → **Open**, or run once:
   ```bash
   xattr -cr /Applications/Idiolect.app
   ```

### Homebrew

```bash
brew tap CREE1116/idiolect https://github.com/CREE1116/idiolect
brew install --cask idiolect
```

### Build from Source

> Requirements: macOS 15+ (Apple Silicon), Xcode Command Line Tools (`swift` 6.0+), Rust (`cargo`)

```bash
git clone https://github.com/CREE1116/idiolect.git
cd idiolect

cargo test --workspace            # 26 zero-dependency Rust unit tests
./scripts/build_app.sh            # Build dist/Idiolect.app
./scripts/build_dmg.sh            # Package dist/Idiolect-macos-arm64.dmg
open dist/Idiolect.app
```

---

## Links & License

- [Architecture](ARCHITECTURE.md) · [Benchmark Harness](bench/README.md) · [Core Library (`packages/idiolect`)](packages/idiolect/README.md) · [Hugging Face Model (`Global v0.6`)](https://huggingface.co/lCREEl/idiolect-asr-0.6b-global-v0.6-8bit)
- [CHANGELOG.md](CHANGELOG.md) · [CONTRIBUTING.md](CONTRIBUTING.md) · [SECURITY.md](SECURITY.md)
- MIT License — see [LICENSE](LICENSE).
