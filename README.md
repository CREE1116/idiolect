<div align="center">
  <img src="assets/AppIcon.svg" width="84" height="84" alt="Idiolect" />
  <h1>Idiolect</h1>
  <p><b>A 100% local macOS Push-to-Talk voice input app that adapts to how you actually speak.</b></p>
  <p>Zero cloud uploads · Apple Silicon 1-Pass MLX 0.6B Global (<code>v0.5</code> · KO/EN/JA/ZH) · Zero-dependency Rust Core</p>

  <p>
    <a href="https://github.com/CREE1116/idiolect/releases/latest/download/Idiolect-macos-arm64.dmg"><img src="https://img.shields.io/badge/Download-macOS%20.dmg-141413?style=flat-square" alt="Download DMG" /></a>
    <a href="https://huggingface.co/lCREEl/idiolect-asr-0.6b-global-v0.5-8bit"><img src="https://img.shields.io/badge/Hugging%20Face-Idiolect--ASR%20Global%20v0.5-15803D?style=flat-square" alt="Hugging Face Model" /></a>
    <a href="https://cree1116.github.io/idiolect/"><img src="https://img.shields.io/badge/Website%20%26%20Docs-Live-5C5B55?style=flat-square" alt="Website" /></a>
    <a href="https://github.com/CREE1116/idiolect/actions/workflows/ci.yml"><img src="https://github.com/CREE1116/idiolect/actions/workflows/ci.yml/badge.svg" alt="CI" /></a>
    <img src="https://img.shields.io/badge/License-MIT-5C5B55?style=flat-square" alt="MIT License" />
  </p>

  <p>
    <b>English</b> · <a href="README.ko.md">한국어</a> &nbsp;|&nbsp;
    <a href="https://cree1116.github.io/idiolect/"><b>Website</b></a> ·
    <a href="https://cree1116.github.io/idiolect/docs/"><b>Docs</b></a> ·
    <a href="#install"><b>Install</b></a> ·
    <a href="https://huggingface.co/lCREEl/idiolect-asr-0.6b-global-v0.5-8bit"><b>MLX Model Card</b></a>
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
| `"uh... let's deploy five twelve megabytes to Supabase"` | `Let's deploy 512MB to Supabase.` | Filler removal + dictionary biasing + number/unit ITN |
| `"at two—no, three PM, send via email instead of Slack"` | `At 3 PM, send via email.` | Mid-sentence self-repair resolution |
| `"어... 수파베이스로 오백십이 메가바이트 배포할게요"` | `Supabase로 512MB 배포할게요.` | Bilingual Ko-En code-switching + particle preservation |
| *(You fix a typo right after dictation)* | Automatically fixed in that app next time | Silent post-edit learning + phonetic anti-poisoning |

---

## Idiolect Studio

<p align="center">
  <img src="assets/readme/studio-preview.png" alt="Idiolect Studio Home & Recent Dictations" width="100%" />
</p>

- **Home**: Interactive dog companion (click to pet · reacts to live mic & LoRA training) + scrollable **Recent Dictations** with one-click copy and inline correction learning.
- **My Words**: One unified per-app & global word list—no cluttered tabs or technical jargon. Frequently used terms and post-edit corrections accumulate automatically and promote to Global when repeated across apps.
- **Auto-Update Check**: Quietly checks GitHub Releases on launch and shows What's New release notes after updating.

---

## Dedicated On-Device Model · `Idiolect-ASR 0.6B Global (v0.6)`

[`lCREEl/idiolect-asr-0.6b-global-v0.6-8bit`](https://huggingface.co/lCREEl/idiolect-asr-0.6b-global-v0.6-8bit) (`960 MB`, 8-bit MLX) is a single 1-pass multilingual model fine-tuned on **23,822 real & synthetic samples** (LoRA `r=24`, frozen `audio_tower`, waveform augmentation) across **Korean, English, Japanese, and Chinese** — switch languages in the app with zero re-downloads.

| Held-Out Benchmark | Stock `Qwen3-ASR 0.6B` | **`Idiolect-ASR Global v0.6`** |
| :--- | :---: | :---: |
| **KO Real (`KsponSpeech` / `Zeroth` / `FLEURS`)** | `0.2740` / `0.0295` / `0.0381` | **`0.1536` (-44%) / `0.0234` / `0.0400`** |
| **KO↔EN `vocab=` & Hard-Negative Guard** | EN `30%` · Hard-Neg `83.3%` | **EN `100%` · Multi `100%` · Hard-Neg `91.7%`** |
| **2-Turn Context Continuity (`ctx=`)** | `0.1254` | **`0.0000` (`5/5`, 100%)** |
| **EN Real (`DisfluencySpeech` / `FLEURS`)** | `0.1457` (`55%` filler) / `0.0541` | **`0.0456` / `0.0398` (-26%)** |
| **JA / ZH Real (`FLEURS`) & `vocab=`** | JA `0.1091` · ZH `0.0676` | **JA `0.0755` (`100%`) · ZH `0.0473` (`100%`)** |

<p align="center">
  <img src="assets/readme/ablation-benchmark.svg" alt="Idiolect 3-Stage Ablation Benchmark (Stock vs v0.6 Only vs Full Pipeline)" width="100%" />
</p>

<p align="center">
  <img src="assets/readme/personalization-loop.svg" alt="Idiolect 4-Layer Silent Personalization Engine" width="100%" />
</p>

- **2-Mode Engine**: Run immediately with **`0 MB` Apple On-Device mode**, or enable **`~960 MB` Idiolect-ASR 0.6B Global v0.6 (MLX)** for 1-pass refinement with `ctx=` 2-turn continuity, messenger `style=casual`, and repetition-loop guard.
- **Acoustic RAG (Per-Window Temporal NMS, `<0.5ms`)**: Taps `audio_tower` 0.5s phonetic windows from **both corrected and unedited utterances** (unlimited external memory, `0700`/`0600`). At inference time, retrieves closest phonetic matches per time window with zero hardcoded rules — naturally picking `Docker` in VS Code, `도커` in KakaoTalk, and `ドッカー` in Japanese Slack — with an interactive **Voice Memory Explorer** radial radar in the app.
- **End-to-End Audio + Decoder Personal LoRA (`r=4`)**: Adapts both `audio_tower.layers[-2:] + proj1/2` (`228 KB`) and the Qwen3 decoder (`4.5 MB`) on confirmed edits (`autoApplied`, rescued via token-LCS & space-insensitive phonetic checks) and implicit positive utterances (2:1 balance), with automatic re-adaptation on base model upgrades.

---

## Audio Craft & Privacy

<p align="center">
  <img src="assets/readme/pipeline-diagram.svg" alt="Idiolect End-to-End Local Voice Pipeline" width="100%" />
</p>

- **Zero-Config Auto Background Noise Suppression (Rust DSP)**: Bit-exact bypass in quiet rooms (`<-47 dBFS`); automatically engages an 80Hz high-pass filter + adaptive Wiener suppressor when AC/fan/cafe noise is detected.
- **Bluetooth A2DP Stereo Protection**: Uses pure CoreAudio HAL (`AudioDeviceCreateIOProcIDWithBlock`) on the built-in mic so AirPods / Bluetooth headphones never degrade to mono HFP.
- **Real-Time Speaker Echo Cancellation (AEC)**: Dictate while YouTube or music plays from your Mac's speakers.
- **100% Local-First**: Zero external telemetry or audio uploads. All personalization lives on-device in SQLite (`0600`) and restricted Personal LoRA directories (`0700`/`0600`), storing only `audio_tower` feature tensors and user-confirmed correction text while discarding raw PCM audio immediately.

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

cargo test --workspace            # 24 zero-dependency Rust unit tests
./scripts/build_app.sh            # Build dist/Idiolect.app
./scripts/build_dmg.sh            # Package dist/Idiolect-macos-arm64.dmg
open dist/Idiolect.app
```

---

## Links & License

- [Website](https://cree1116.github.io/idiolect/) · [Documentation](https://cree1116.github.io/idiolect/docs/) · [Hugging Face Model (`Global v0.5`)](https://huggingface.co/lCREEl/idiolect-asr-0.6b-global-v0.5-8bit)
- [CHANGELOG.md](CHANGELOG.md) · [CONTRIBUTING.md](CONTRIBUTING.md) · [SECURITY.md](SECURITY.md)
- MIT License — see [LICENSE](LICENSE).
