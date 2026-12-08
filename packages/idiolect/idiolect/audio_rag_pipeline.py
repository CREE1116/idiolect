"""Personalized Audio RAG Pipeline: Two-Tower Retrieval + 1-Shot Accent EMA + Wide+FM Reranking + Confirmed-Only Phonetic NMS.

Model-agnostic, OS-independent pure NumPy personalization engine that plugs into any ASR model
providing frame-level audio encoder features (e.g., Qwen3-ASR audio_tower `[T, 1024]`).
"""

from __future__ import annotations

import json
import os
import re
from pathlib import Path
from typing import Iterable

import numpy as np

from .fm_reranker import OnlineFMReranker
from .phoneme import to_phonemes, weighted_phoneme_similarity
from .recommender import extract_memory_terms
from .two_tower import AudioTextTwoTower


def _chmod_safe(path: Path, mode: int) -> None:
    try:
        os.chmod(path, mode)
    except OSError:
        pass


def extract_salient_rag_terms(
    text: str,
    known_casing: dict[str, str] | None = None,
    vocab_list: Iterable[str] = (),
    max_terms: int = 4,
) -> list[str]:
    """Extract only salient proper/domain terms (blocks generic Korean verb/adverb pollution)."""
    found: list[str] = []
    seen: set[str] = set()
    low = text.lower()

    known = dict(known_casing or {})
    for v in vocab_list:
        if v and v.strip():
            known[v.strip().lower()] = v.strip()

    for k, canon in known.items():
        if len(k) >= 2 and k in low and k not in seen:
            if k.isascii() and len(k) <= 3:
                if not re.search(rf"(?<![A-Za-z0-9]){re.escape(k)}(?![A-Za-z0-9])", low):
                    continue
            seen.add(k)
            found.append(canon)

    for t in extract_memory_terms(text, max_terms=max_terms):
        is_en_or_kata = any(c.isascii() and c.isalpha() for c in t) or any(
            "\u30a0" <= c <= "\u30ff" for c in t
        )
        if is_en_or_kata and t.lower() not in seen:
            seen.add(t.lower())
            found.append(t)

    return found[:max_terms]


class AudioRAGPipeline:
    """End-to-end 3-stage personalized Audio RAG recommender (Retrieval -> Wide+FM Ranking -> Phonetic NMS).

    Stages:
      1. Retrieval (<0.5ms): Audio-Text Two-Tower with sharp peak guard + 1-Shot Accent EMA prototypes.
      2. Ranking (<0.2ms): Online Wide+FM reranker using (app x term, prev x term, lang x term) crosses.
      3. Re-ranking: Confirmed-Only Phonetic NMS suppresses phonetically colliding distractors once
         the user has confirmed or corrected the preferred spelling.
    """

    def __init__(
        self,
        storage_dir: str | Path,
        two_tower_path: str | Path | None = None,
        pref_filename: str = "qwen_pref.json",
        tt_vecs_filename: str = "qwen_tt_personal.npz",
        fm_filename: str = "qwen_fm.npz",
    ) -> None:
        self.storage_dir = Path(storage_dir)
        self.storage_dir.mkdir(parents=True, exist_ok=True)
        _chmod_safe(self.storage_dir, 0o700)

        self.pref_path = self.storage_dir / pref_filename
        self.tt_vecs_path = self.storage_dir / tt_vecs_filename
        self.fm = OnlineFMReranker(storage_path=self.storage_dir / fm_filename)
        self.two_tower: AudioTextTwoTower | None = None
        if two_tower_path is not None and Path(two_tower_path).exists():
            self.load_two_tower(two_tower_path)

        self.confirm: dict[str, int] = {}
        self.correct: dict[str, int] = {}
        self.casing: dict[str, str] = {}
        self.recent_terms: list[str] = []
        self.personal_tt: dict[str, np.ndarray] = {}
        self._last_suggested: list[str] = []
        self.load()

    def load_two_tower(self, weights_path: str | Path) -> bool:
        p = Path(weights_path)
        if not p.exists():
            return False
        try:
            self.two_tower = AudioTextTwoTower(p)
            return True
        except Exception:
            self.two_tower = None
            return False

    def load(self) -> None:
        if self.pref_path.exists():
            try:
                d = json.loads(self.pref_path.read_text(encoding="utf-8"))
                self.confirm = {str(k): int(v) for k, v in (d.get("confirm") or {}).items()}
                self.correct = {str(k): int(v) for k, v in (d.get("correct") or {}).items()}
                self.casing = {str(k): str(v) for k, v in (d.get("casing") or {}).items()}
            except Exception:
                pass
        if self.tt_vecs_path.exists():
            try:
                with np.load(self.tt_vecs_path) as z:
                    self.personal_tt = {k: z[k].astype(np.float32) for k in z.files}
            except Exception:
                pass

    def save(self) -> None:
        try:
            self.pref_path.write_text(
                json.dumps(
                    {"confirm": self.confirm, "correct": self.correct, "casing": self.casing},
                    ensure_ascii=False,
                ),
                encoding="utf-8",
            )
            _chmod_safe(self.pref_path, 0o600)
        except Exception:
            pass
        if self.personal_tt:
            try:
                np.savez(
                    self.tt_vecs_path,
                    **{k: v.astype(np.float16) for k, v in self.personal_tt.items()},
                )
                _chmod_safe(self.tt_vecs_path, 0o600)
            except Exception:
                pass
        try:
            self.fm.save()
        except Exception:
            pass

    def clear_personal_vectors(self) -> None:
        self.personal_tt.clear()
        try:
            self.tt_vecs_path.unlink(missing_ok=True)
        except OSError:
            pass

    def two_tower_hits(self, af_np: np.ndarray, pool_terms: list[str]) -> list[str]:
        if self.two_tower is None or af_np is None or af_np.size == 0 or not pool_terms:
            return []
        q = self.two_tower.encode_audio_windows(af_np, win=6, stride=3)
        if q.shape[0] == 0:
            return []
        vecs = [
            self.personal_tt.get(t.lower(), self.two_tower.encode_term(t))
            for t in pool_terms
        ]
        item_mat = np.stack(vecs, axis=0)
        max_sims = np.max(q @ item_mat.T, axis=0)
        ranked = sorted(zip(pool_terms, [float(s) for s in max_sims]), key=lambda kv: -kv[1])
        if not ranked:
            return []
        scores_only = [s for _, s in ranked]
        top_s = scores_only[0]
        med_s = float(np.median(scores_only))
        if top_s < 0.62 or (top_s - med_s) < 0.14:
            return []
        return [t for t, sc in ranked[:2] if sc >= 0.60 and sc >= top_s - 0.06]

    def blend_accent_prototype(self, af_np: np.ndarray, term: str) -> None:
        if self.two_tower is None or af_np is None or af_np.size == 0:
            return
        q = self.two_tower.encode_audio_windows(af_np, win=6, stride=3)
        if q.shape[0] == 0:
            return
        k = term.lower()
        base_v = self.personal_tt.get(k, self.two_tower.encode_term(term))
        best_q = q[int(np.argmax(q @ base_v))]
        blended = 0.55 * base_v + 0.45 * best_q
        blended = blended / max(float(np.linalg.norm(blended)), 1e-8)
        self.personal_tt[k] = blended.astype(np.float32)

    def rank_and_nms(
        self,
        audio_hits: list[str],
        vocab_hits: list[str],
        app_bundle: str = "",
        language: str = "Korean",
        max_terms: int = 8,
    ) -> list[str]:
        cand_map: dict[str, dict] = {}

        def add(term: str, *, from_audio: bool = False, from_vocab: bool = False, rank_idx: int = 0) -> None:
            t = term.strip()
            if len(t) < 2:
                return
            k = t.lower()
            canon = self.casing.get(k, t)
            cur = cand_map.get(k)
            if cur is None:
                cand_map[k] = {
                    "term": canon,
                    "audio": from_audio,
                    "vocab": from_vocab,
                    "v_rank": rank_idx if from_vocab else 99,
                }
            else:
                cur["audio"] = cur["audio"] or from_audio
                cur["vocab"] = cur["vocab"] or from_vocab
                if from_vocab:
                    cur["v_rank"] = min(cur["v_rank"], rank_idx)

        for i, t in enumerate(vocab_hits):
            add(t, from_vocab=True, rank_idx=i)
        for i, t in enumerate(audio_hits):
            add(t, from_audio=True, rank_idx=i)
        if not cand_map:
            return []

        scored: list[tuple[float, str, str, int, int]] = []
        for k, info in cand_map.items():
            term = info["term"]
            corr = self.correct.get(k, 0)
            conf = self.confirm.get(k, 0)
            idxs, vals = self.fm.featurize(
                term=term,
                audio_sim=(0.90 if info["audio"] else 0.0),
                freq=min(1.0, conf / 5.0),
                corr=min(1.0, corr / 2.0),
                explicit=(k in self.casing),
                app=app_bundle,
                lang=language,
                prev_terms=self.recent_terms,
            )
            p_fm = self.fm.predict_proba(idxs, vals)
            sc = (
                (0.55 if info["vocab"] else 0.0)
                + (0.30 if info["audio"] else 0.0)
                + 0.35 * p_fm
                + min(0.60, 0.35 * corr + 0.15 * conf)
                - (0.02 * info["v_rank"] if info["vocab"] else 0.0)
            )
            ph = to_phonemes(term)
            scored.append((sc, term, ph, corr, conf))

        scored.sort(key=lambda x: -x[0])
        kept: list[tuple[str, str, int, int]] = []
        for _, term, ph, corr, conf in scored:
            if len(kept) >= max_terms:
                break
            suppressed = False
            if ph:
                for _, k_ph, k_corr, k_conf in kept:
                    winner_confirmed = (k_corr > corr) or (k_conf > conf and k_conf > 0)
                    if winner_confirmed and k_ph and weighted_phoneme_similarity(ph, k_ph) >= 0.70:
                        suppressed = True
                        break
            if not suppressed:
                kept.append((term, ph, corr, conf))
        result = [t for t, _, _, _ in kept]
        self._last_suggested = list(result)
        return result

    def retrieve(
        self,
        af_np: np.ndarray | None,
        vocab_pool: list[str] | None = None,
        extra_audio_hits: list[str] | None = None,
        app_bundle: str = "",
        language: str = "Korean",
        max_terms: int = 8,
    ) -> tuple[list[str], list[str]]:
        """Full retrieval + ranking + Phonetic NMS pass. Returns (final_vocab, audio_hits)."""
        pool = list(dict.fromkeys(list(vocab_pool or []) + list(self.casing.values())))
        tt_hits = self.two_tower_hits(af_np, pool) if (af_np is not None and pool) else []
        merged_audio = list(dict.fromkeys(tt_hits + list(extra_audio_hits or [])))
        final_vocab = self.rank_and_nms(
            audio_hits=merged_audio,
            vocab_hits=list(vocab_pool or []),
            app_bundle=app_bundle,
            language=language,
            max_terms=max_terms,
        )
        return final_vocab, merged_audio

    def learn(
        self,
        af_np: np.ndarray | None,
        corrected_text: str,
        vocab_pool: Iterable[str] = (),
        app_bundle: str = "",
        language: str = "Korean",
        is_correction: bool = True,
    ) -> list[str]:
        """Update 1-Shot Accent EMA, confirmation counts, and Online Wide+FM reranker."""
        salient = extract_salient_rag_terms(corrected_text, known_casing=self.casing, vocab_list=vocab_pool)
        pos_keys = {t.lower() for t in salient}

        for t in salient:
            k = t.lower()
            self.casing[k] = t
            self.confirm[k] = self.confirm.get(k, 0) + 1
            if is_correction:
                self.correct[k] = self.correct.get(k, 0) + 1
            if af_np is not None:
                self.blend_accent_prototype(af_np, t)
            idxs, vals = self.fm.featurize(
                term=t,
                explicit=True,
                app=app_bundle,
                lang=language,
                prev_terms=self.recent_terms,
                freq=min(1.0, self.confirm[k] / 5.0),
                corr=min(1.0, self.correct.get(k, 0) / 2.0),
            )
            self.fm.update(idxs, vals, label=1.0, sample_weight=(1.5 if is_correction else 1.0))

        for st in self._last_suggested:
            sk = st.lower()
            if sk not in pos_keys:
                idxs, vals = self.fm.featurize(
                    term=st,
                    explicit=(sk in self.casing),
                    app=app_bundle,
                    lang=language,
                    prev_terms=self.recent_terms,
                )
                self.fm.update(idxs, vals, label=0.0, sample_weight=0.5)

        if salient:
            self.recent_terms = (self.recent_terms + salient)[-5:]
            self.save()
        return salient

    def refine_from_history(
        self,
        samples: list[dict],
        epochs: int = 2,
    ) -> dict:
        """Jointly refine Two-Tower personal prototypes and Wide+FM reranker after Audio-Tower LN updates.

        Each sample dict contains:
          - af_new: np.ndarray [T, D] recomputed with the newly adapted audio_tower
          - text: str confirmed/corrected text
          - app_bundle: str
          - language: str
          - is_correction: bool
        This keeps the recommender's audio space synchronized with the adapted audio_tower (zero drift)
        and stabilizes Wide+FM weights across the user's full accumulated history in <0.3s.
        """
        if not samples:
            return {"refined_terms": 0, "fm_updates": 0}

        # Refresh personal Two-Tower accent prototypes in the updated audio_tower space
        # without wiping prototypes already learned from unedited positive utterances.
        term_counts: dict[str, int] = {}
        term_corrs: dict[str, int] = {}
        term_casing: dict[str, str] = dict(self.casing)

        extracted: list[tuple[dict, list[str]]] = []
        for s in samples:
            txt = (s.get("text") or "").strip()
            if not txt:
                continue
            salient = extract_salient_rag_terms(txt, known_casing=term_casing)
            if not salient:
                continue
            extracted.append((s, salient))
            for t in salient:
                k = t.lower()
                term_casing[k] = t
                term_counts[k] = term_counts.get(k, 0) + 1
                if s.get("is_correction", True):
                    term_corrs[k] = term_corrs.get(k, 0) + 1

        if not extracted:
            return {"refined_terms": 0, "fm_updates": 0}

        self.casing.update(term_casing)
        for k, c in term_counts.items():
            self.confirm[k] = max(self.confirm.get(k, 0), c)
        for k, c in term_corrs.items():
            self.correct[k] = max(self.correct.get(k, 0), c)

        # 1. Recompute 1-Shot Accent EMA prototypes from the newly adapted audio_tower features
        refined_terms: set[str] = set()
        for s, salient in extracted:
            af_new = s.get("af_new")
            if af_new is not None and af_new.size > 0:
                for t in salient:
                    self.blend_accent_prototype(af_new, t)
                    refined_terms.add(t.lower())

        # 2. Replay Wide+FM reranker across history (positives + contrastive cross-app/other-term negatives)
        all_known = list(dict.fromkeys(term_casing.values()))
        fm_updates = 0
        for _ in range(max(1, epochs)):
            prev_window: list[str] = []
            for s, salient in extracted:
                app = s.get("app_bundle", "")
                lang = s.get("language", "Korean")
                is_corr = bool(s.get("is_correction", True))
                pos_keys = {t.lower() for t in salient}
                for t in salient:
                    k = t.lower()
                    idxs, vals = self.fm.featurize(
                        term=t,
                        audio_sim=0.90,
                        freq=min(1.0, self.confirm.get(k, 1) / 5.0),
                        corr=min(1.0, self.correct.get(k, 0) / 2.0),
                        explicit=True,
                        app=app,
                        lang=lang,
                        prev_terms=prev_window,
                    )
                    self.fm.update(idxs, vals, label=1.0, sample_weight=(1.2 if is_corr else 0.8))
                    fm_updates += 1
                # Contrastive negative replay on up to 2 non-occurring known terms
                neg_cands = [w for w in all_known if w.lower() not in pos_keys][:2]
                for nw in neg_cands:
                    nk = nw.lower()
                    idxs, vals = self.fm.featurize(
                        term=nw,
                        audio_sim=0.0,
                        freq=min(1.0, self.confirm.get(nk, 0) / 5.0),
                        corr=min(1.0, self.correct.get(nk, 0) / 2.0),
                        explicit=(nk in self.casing),
                        app=app,
                        lang=lang,
                        prev_terms=prev_window,
                    )
                    self.fm.update(idxs, vals, label=0.0, sample_weight=0.4)
                    fm_updates += 1
                prev_window = (prev_window + salient)[-5:]

        self.save()
        return {"refined_terms": len(refined_terms), "fm_updates": fm_updates}
