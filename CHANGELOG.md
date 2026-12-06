# Changelog

All notable changes to **Idiolect (개인어)** are documented in this file.

## [0.1.0] - 2026-12-07

### Added
- **2-Mode Local Speech Engine**:
  - `Apple On-Device (0 MB)` with `<1ms` zero-dependency Rust core polish (`idiolect-core`)
  - `Idiolect-ASR 0.6B (8-bit MLX)` dedicated persistent local daemon with hybrid live subtitles & `<0.5ms` Rust Top-5 phonetic vocabulary routing
- **3-Layer Silent Personalization**:
  - App-Corpus **TF-IDF Recognition Vocabulary** (`App → Common` auto-promotion)
  - Silent **Post-Edit Replacement Dictionary** (`App → Common` auto-promotion, Hangul liaison/fuzzy matching, anti-poisoning guard, unread `NEW` badges)
  - On-device **Personal LoRA (`r=4`)** with anonymized `audio_tower` feature extraction (raw audio discarded immediately) and real-time step/loss progress
- **macOS Hardware Craft**:
  - Pure CoreAudio HAL capture preserving **Bluetooth A2DP Stereo** quality
  - Smooth 120Hz **MacBook Dynamic Notch HUD**
  - Adaptive Light (Warm Ivory + Ink Outline) / Dark (Warm Charcoal + Ivory Outline) Studio theme
  - 5-sentence **Onboarding Voice Calibration** with animated vector companion
- **Distribution & Automation**:
  - GitHub Actions CI (`macos-15`), Automated Release Packaging, Homebrew Cask (`Casks/idiolect.rb`), `install.sh`, and GitHub Pages official site & documentation
