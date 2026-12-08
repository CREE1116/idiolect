# `idiolect` — Personalized Audio RAG & Voice Reranking Library

OS-independent, pure-NumPy personalization layer for **any local or streaming ASR engine** (Qwen3-ASR, Whisper, Parakeet, etc.).  
Turns any speech-to-text model into a self-adapting voice recognizer in `<1ms` per utterance — with **zero extra neural encoders** and **zero cloud calls**.

## Core Components

| Module | What it does | Cost |
| :--- | :--- | :---: |
| `AudioRAGPipeline` | End-to-end 3-stage Retrieval → Ranking → Phonetic NMS pipeline | `<1.0ms` |
| `AudioTextTwoTower` | Matches frame-level ASR encoder features `[T, D]` against your entire vocabulary + **1-Shot Accent EMA** | `0.71 MB` · `<0.5ms` |
| `OnlineFMReranker` | Wide+FM online reranker using `(app × term, prev × term, lang × term)` crosses | `<0.2ms` |
| `AcousticRAG` | Clean salient-only acoustic memory & 2D voice knowledge graph builder | `<0.3ms` |
| `PersonalPhonemeLexicon` & `phoneme` | Korean Jamo decomposition + cross-script English-to-Hangul weighted phonetic similarity + Confirmed-Only Phonetic NMS | `<0.1ms` |

## Quick Start

```bash
pip install -e packages/idiolect
```

```python
import numpy as np
from idiolect import AudioRAGPipeline

rag = AudioRAGPipeline(
    storage_dir="~/.idiolect_rag",
    two_tower_path="qwen_two_tower_v0.1.npz",  # optional 0.71MB Audio-Text Two-Tower
)

# 1. Retrieve & rank personalized vocab hints directly from ASR audio_tower features [T, 1024]
audio_features = np.zeros((24, 1024), dtype=np.float32)
vocab_hints, audio_hits = rag.retrieve(
    audio_features,
    vocab_pool=["Supabase", "Superbase", "Docker", "Kubernetes"],
    app_bundle="com.microsoft.VSCode",
    language="Korean",
    max_terms=8,
)

# 2. Pass `vocab_hints` into your ASR prompt / biasing decoder, then learn silently on user edits:
rag.learn(
    audio_features,
    corrected_text="Supabase로 Docker 배포할게요",
    vocab_pool=["Supabase", "Superbase", "Docker"],
    app_bundle="com.microsoft.VSCode",
    language="Korean",
    is_correction=True,
)
# Next utterance: Confirmed-Only Phonetic NMS automatically suppresses "Superbase" in favor of "Supabase".
```

## Proven Benchmark Gains (`bench/run.py`)

Measured on top of `Idiolect-ASR 0.6B Global v0.6`:
- **Personal recordings (`real_self_v1`, n=265)**: `mix.latin_term_recall` `0.677 → 0.807` (`+12.9%p`), `term.b_wer` `0.323 → 0.194` (`-40.0%`), `distractor_inserted` `-77.6%`, mean injected candidates `8.02 → 2.64`.
- **Public generalization (`public_v0`, n=260)**: `mix.mer` `-24.4%`, `term.u_wer` `-53.8%`.

## License

MIT License — part of the [Idiolect](https://github.com/CREE1116/idiolect) monorepo.
