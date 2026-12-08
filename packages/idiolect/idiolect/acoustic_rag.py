"""Zero-Extra-Encoder Acoustic RAG using Per-Window Temporal NMS over any ASR audio encoder [T, D].

Works with any local ASR model (Qwen3-ASR, Whisper, Parakeet, SenseVoice, Wav2Vec2, etc.)
by directly reusing its audio encoder frame tensor H: [T, D] — 0 MB extra encoder memory,
0 ms extra encoding overhead, and <0.5 ms retrieval via NumPy matrix multiplication.
"""

from __future__ import annotations

import json
import math
import os
import re
import time
from pathlib import Path

import numpy as np

from .phoneme import detect_script_lang
from .types import Candidate, CandidateSpan, EngineContext

_EN_TERM_RE = re.compile(r"[A-Za-z][A-Za-z0-9]*(?:\.[A-Za-z0-9]+|[-_][A-Za-z0-9]+)*")
_KO_TERM_RE = re.compile(r"[가-힣]{2,12}")
_JA_KATA_RE = re.compile(r"[\u30a0-\u30ff]{2,16}")
_CJK_TERM_RE = re.compile(r"[\u4e00-\u9fff]{2,8}")

_STOPWORDS = frozenset({
    "the", "and", "for", "with", "this", "that", "from", "have", "will", "your", "just", "like",
    "오늘", "내일", "어제", "지금", "그냥", "일단", "진짜", "정말", "너무", "조금", "많이", "다시",
    "해서", "하고", "하는", "있는", "없는", "되는", "같은", "이런", "저런", "그런", "우리", "제가",
    "내가", "여기", "거기", "저기", "이거", "그거", "저거", "이제", "그리고", "그래서", "그런데",
})


def _chmod_safe(path: Path, mode: int) -> None:
    try:
        os.chmod(path, mode)
    except OSError:
        pass


def extract_audio_windows(af_np: np.ndarray, win: int = 6, stride: int = 3) -> np.ndarray:
    """Slice audio encoder output [T, D] into L2-normalized sliding temporal windows [M, D]."""
    arr = np.asarray(af_np, dtype=np.float32)
    if arr.ndim == 3 and arr.shape[0] == 1:
        arr = arr[0]
    if arr.ndim != 2 or arr.shape[0] == 0:
        return np.zeros((0, 0), dtype=np.float32)

    t_len, dim = arr.shape
    if t_len <= win:
        v = arr.mean(axis=0, keepdims=True)
    else:
        starts = list(range(0, t_len - win + 1, stride))
        if starts[-1] + win < t_len:
            starts.append(t_len - win)
        v = np.stack([arr[s : s + win].mean(axis=0) for s in starts], axis=0)

    norms = np.linalg.norm(v, axis=1, keepdims=True)
    norms = np.where(norms < 1e-8, 1.0, norms)
    return (v / norms).astype(np.float32)


def extract_rag_terms(text: str) -> list[str]:
    """Extract salient content words (EN / KO / JA Katakana / CJK) from an utterance."""
    if not text or not text.strip():
        return []
    found: list[str] = []
    seen: set[str] = set()
    for regex in (_EN_TERM_RE, _JA_KATA_RE, _KO_TERM_RE, _CJK_TERM_RE):
        for m in regex.findall(text):
            lm = m.lower()
            if len(lm) < 2 or lm in _STOPWORDS or lm in seen:
                continue
            seen.add(lm)
            found.append(m)
            if len(found) >= 12:
                return found
    return found


class AcousticRAG:
    """Model-agnostic external phonetic memory with Per-Window Temporal NMS."""

    def __init__(
        self,
        storage_dir: str | Path | None = None,
        *,
        max_entries: int = 4000,
        win: int = 6,
        stride: int = 3,
        frame_hz: float = 12.5,
        merge_cos: float = 0.94,
    ):
        self.storage_dir = Path(storage_dir) if storage_dir else None
        self.max_entries = max_entries
        self.win = win
        self.stride = stride
        self.frame_hz = frame_hz
        self.merge_cos = merge_cos

        self.vectors: np.ndarray | None = None  # [N, D] L2-normalized
        self.meta: list[dict] = []
        if self.storage_dir is not None:
            self._load()

    def _load(self) -> None:
        assert self.storage_dir is not None
        vec_path = self.storage_dir / "vectors.npy"
        meta_path = self.storage_dir / "meta.json"
        if vec_path.exists() and meta_path.exists():
            try:
                vecs = np.load(str(vec_path)).astype(np.float32)
                meta = json.loads(meta_path.read_text(encoding="utf-8"))
                if vecs.ndim == 2 and len(meta) == vecs.shape[0]:
                    self.vectors = vecs
                    self.meta = meta
            except Exception:
                self.vectors = None
                self.meta = []

    def _save(self) -> None:
        if self.storage_dir is None or self.vectors is None:
            return
        self.storage_dir.mkdir(parents=True, exist_ok=True)
        _chmod_safe(self.storage_dir, 0o700)
        vec_path = self.storage_dir / "vectors.npy"
        meta_path = self.storage_dir / "meta.json"
        np.save(str(vec_path), self.vectors.astype(np.float16))
        meta_path.write_text(json.dumps(self.meta, ensure_ascii=False), encoding="utf-8")
        _chmod_safe(vec_path, 0o600)
        _chmod_safe(meta_path, 0o600)

    def remember(
        self,
        audio_features: np.ndarray,
        text: str,
        *,
        context: EngineContext | None = None,
        terms: list[str] | None = None,
        is_correction: bool = True,
    ) -> int:
        """Store normalized temporal windows from H: [T, D] linked to orthographic term(s)."""
        ctx = context or EngineContext()
        wins = extract_audio_windows(audio_features, win=self.win, stride=self.stride)
        if wins.shape[0] == 0:
            return 0
        # Reset memory if encoder dimension changed (e.g. swapped Whisper <-> Qwen3-ASR)
        if self.vectors is not None and self.vectors.shape[1] != wins.shape[1]:
            self.vectors = None
            self.meta = []

        term_list = [t.strip() for t in terms if t and t.strip()] if terms else extract_rag_terms(text)
        if not term_list:
            return 0

        now = time.time()
        added = 0
        # Map each term proportionally to its approximate temporal window in the utterance
        n_w = wins.shape[0]
        n_t = len(term_list)
        for idx, term in enumerate(term_list):
            w_idx = min(n_w - 1, int(round((idx + 0.5) * n_w / n_t - 0.5)))
            vec = wins[w_idx]
            lang = ctx.lang or detect_script_lang(term)

            # Online centroid merge for identical (term, app, lang) with high cosine similarity
            merged = False
            if self.vectors is not None and len(self.meta) > 0:
                sims = self.vectors @ vec
                for i, m in enumerate(self.meta):
                    if (
                        m["term"] == term
                        and m["app"] == ctx.app
                        and m["lang"] == lang
                        and float(sims[i]) >= self.merge_cos
                    ):
                        cnt = m["count"] + 1
                        new_v = (self.vectors[i] * m["count"] + vec) / cnt
                        nrm = float(np.linalg.norm(new_v))
                        self.vectors[i] = new_v / max(nrm, 1e-8)
                        m["count"] = cnt
                        m["is_correction"] = bool(m["is_correction"] or is_correction)
                        m["updated_at"] = now
                        merged = True
                        break

            if not merged:
                if self.vectors is None:
                    self.vectors = vec[None, :]
                else:
                    self.vectors = np.vstack([self.vectors, vec[None, :]])
                self.meta.append({
                    "term": term,
                    "app": ctx.app,
                    "lang": lang,
                    "count": 1,
                    "is_correction": bool(is_correction),
                    "updated_at": now,
                })
                added += 1

        if self.vectors is not None and self.vectors.shape[0] > self.max_entries:
            keep = self.vectors.shape[0] - self.max_entries
            self.vectors = self.vectors[keep:]
            self.meta = self.meta[keep:]

        self._save()
        return added

    def retrieve_spans(
        self,
        audio_features: np.ndarray,
        *,
        context: EngineContext | None = None,
        min_cos: float = 0.72,
        top_k_per_window: int = 3,
        max_spans: int = 6,
    ) -> list[CandidateSpan]:
        """Per-Window Temporal NMS returning time-aligned CandidateSpans in <0.5ms."""
        if self.vectors is None or len(self.meta) == 0:
            return []
        wins = extract_audio_windows(audio_features, win=self.win, stride=self.stride)
        if wins.shape[0] == 0 or wins.shape[1] != self.vectors.shape[1]:
            return []

        ctx = context or EngineContext()
        # [M, N] cosine similarity matrix (single BLAS matmul)
        sim_mat = wins @ self.vectors.T

        # Precompute context bonuses [N]
        bonuses = np.zeros(len(self.meta), dtype=np.float32)
        for i, m in enumerate(self.meta):
            b = 0.0
            if ctx.app and m["app"] == ctx.app:
                b += 0.15
            if ctx.lang and m["lang"] == ctx.lang:
                b += 0.08
            if m["is_correction"]:
                b += 0.05
            b += min(0.06, 0.02 * math.log1p(m["count"]))
            bonuses[i] = b

        # Per-window NMS: select top candidates per time window, then deduplicate by best term
        best_by_term: dict[str, tuple[float, int, list[Candidate]]] = {}
        for w_idx in range(sim_mat.shape[0]):
            row_cos = sim_mat[w_idx]
            valid = np.where(row_cos >= min_cos)[0]
            if valid.size == 0:
                continue
            scores = row_cos[valid] + bonuses[valid]
            order = np.argsort(-scores)

            cands: list[Candidate] = []
            seen_terms: set[str] = set()
            for pos in order:
                mi = int(valid[pos])
                m = self.meta[mi]
                t_low = m["term"].lower()
                if t_low in seen_terms:
                    continue
                seen_terms.add(t_low)
                cands.append(
                    Candidate(
                        text=m["term"],
                        lang=m["lang"],
                        score=round(float(min(1.0, scores[pos])), 4),
                        source="acoustic_rag",
                    )
                )
                if len(cands) >= top_k_per_window:
                    break

            if not cands:
                continue
            winner = cands[0]
            winner_raw = float(scores[order[0]])
            key = winner.text.lower()
            prev = best_by_term.get(key)
            if prev is None or winner_raw > prev[0]:
                best_by_term[key] = (winner_raw, w_idx, cands)

        ranked = sorted(best_by_term.values(), key=lambda x: -x[0])[:max_spans]
        # Return in chronological window order
        ranked.sort(key=lambda x: x[1])

        spans: list[CandidateSpan] = []
        for _, w_idx, cands in ranked:
            start_s = round((w_idx * self.stride) / self.frame_hz, 2)
            end_s = round((w_idx * self.stride + self.win) / self.frame_hz, 2)
            spans.append(
                CandidateSpan(
                    phonemes="",
                    candidates=cands,
                    start_sec=start_s,
                    end_sec=end_s,
                )
            )
        return spans

    def retrieve_terms(
        self,
        audio_features: np.ndarray,
        *,
        context: EngineContext | None = None,
        min_cos: float = 0.72,
        max_terms: int = 6,
    ) -> list[str]:
        spans = self.retrieve_spans(
            audio_features,
            context=context,
            min_cos=min_cos,
            top_k_per_window=1,
            max_spans=max_terms,
        )
        return [s.candidates[0].text for s in spans if s.candidates]
