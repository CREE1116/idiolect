# `idiolect` — Phonetic Candidate & Zero-Extra-Encoder Acoustic RAG Core

Model-agnostic, OS-independent (`macOS` · `Linux` · `Windows`) Python library with a single dependency (`numpy`).

Rather than replacing your ASR or LLM refiner, `idiolect` narrows spoken/phonemic spans to **Top-K multilingual orthographic candidates** (`CandidateSpan`), so any downstream ASR or agent can pick the exact spelling using full audio + context.

## Quick Start

```python
from idiolect import EngineContext, PhoneticEngine

engine = PhoneticEngine(storage_dir="~/.idiolect")

# 1. Register multilingual variants (zero-shot via G2P, no audio needed)
engine.register_term("Docker", lang="en", context=EngineContext(app="vscode"))
engine.register_term("도커", lang="ko", context=EngineContext(app="kakaotalk"))
engine.register_term("ドッカー", lang="ja", context=EngineContext(app="slack"))
engine.register_term("PostgreSQL", lang="en")

# 2. Suggest multilingual candidates from phonemes or a noisy draft (<1ms)
spans = engine.suggest(draft_text="포스트 그레스 큐 엘 쿼리", context=EngineContext(app="vscode"))
# -> [CandidateSpan(..., candidates=[Candidate("PostgreSQL", "en", 0.89, "personal_phoneme")])]

# 3. Zero-Extra-Encoder Acoustic RAG: pass any ASR model's [T, D] audio encoder tensor directly
engine.observe("Docker", audio_features=H_prev, context=EngineContext(app="vscode", lang="en"))
spans = engine.suggest(audio_features=H_curr, context=EngineContext(app="vscode", lang="en"))
```
