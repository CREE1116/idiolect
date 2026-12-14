//! Unified Personalization Harness Engine (`PersonalHarness`).
//!
//! Combines:
//!   - Multiscale `AudioTextTwoTower` (`wins = [4, 6, 9]` + Z-score peak guard)
//!   - `AcousticRAG` with syllable-proportional variable slicing & Zero Hard-Drop `K = 3` K-means
//!   - `OnlineFMReranker` (context-aware AdaGrad FM)
//!   - Count-adaptive Empirical Bayes Pull + Elastic Standard Phoneme Tether (`+0.08 * std_v`)
//!   - Contrastive Push (`beta = 0.25 / (1 + 0.5 * confirm[neg])`, guardrails: 2..=18 chars, <=2 words)
//!   - Online regularized logistic `rank_w` learning
//!   - Audio-Phonetic Dual-Verified `audio_verified_post_rescue`

use std::collections::{HashMap, HashSet};
use std::path::Path;

use crate::acoustic_rag::AcousticRAG;
use crate::fm_reranker::OnlineFMReranker;
use crate::phonetic::cross_script_similarity;
use crate::two_tower::{
    dot, extract_term_audio_vector, l2_normalize_in_place, to_upa_phonemes, AudioTextTwoTower,
};

fn upa_similarity(a: &str, b: &str) -> f32 {
    let pa: Vec<char> = to_upa_phonemes(a).chars().filter(|c| !c.is_whitespace()).collect();
    let pb: Vec<char> = to_upa_phonemes(b).chars().filter(|c| !c.is_whitespace()).collect();
    if pa.is_empty() || pb.is_empty() {
        return 0.0;
    }
    let n = pa.len();
    let m = pb.len();
    let mut dp: Vec<usize> = (0..=m).collect();
    for i in 1..=n {
        let mut prev = dp[0];
        dp[0] = i;
        for j in 1..=m {
            let tmp = dp[j];
            let cost = usize::from(pa[i - 1] != pb[j - 1]);
            dp[j] = (dp[j] + 1).min(dp[j - 1] + 1).min(prev + cost);
            prev = tmp;
        }
    }
    1.0 - (dp[m] as f32) / (n.max(m) as f32)
}

#[inline]
fn phonetic_dual_sim(a: &str, b: &str) -> f32 {
    cross_script_similarity(a, b).max(upa_similarity(a, b))
}

#[derive(Debug, Clone)]
pub struct HarnessRetrieval {
    pub vocab_hints: Vec<String>,
    pub audio_matched_terms: Vec<String>,
    pub scores: Vec<(String, f32)>,
}

pub struct PersonalHarness {
    pub two_tower: Option<AudioTextTwoTower>,
    pub acoustic_rag: AcousticRAG,
    pub fm: OnlineFMReranker,
    pub personal_tt: HashMap<String, Vec<f32>>,
    pub obs_count: HashMap<String, u32>,
    pub confirm: HashMap<String, u32>,
    /// Online-learned linear fusion weights: [w_vocab_prior, w_audio_tt, w_fm, w_hist]
    pub rank_w: [f32; 4],
    pub prev_terms: Vec<String>,
}

impl Default for PersonalHarness {
    fn default() -> Self {
        Self::new()
    }
}

impl PersonalHarness {
    pub fn new() -> Self {
        Self {
            two_tower: None,
            acoustic_rag: AcousticRAG::new(),
            fm: OnlineFMReranker::new(8192, 16),
            personal_tt: HashMap::new(),
            obs_count: HashMap::new(),
            confirm: HashMap::new(),
            rank_w: [0.25, 1.40, 0.85, 0.35],
            prev_terms: Vec::new(),
        }
    }

    pub fn load_two_tower_npz(&mut self, path: &Path) -> Result<(), String> {
        let tt = AudioTextTwoTower::load_npz(path)?;
        self.two_tower = Some(tt);
        Ok(())
    }

    /// Retrieve top-K personalized `vocab=` hints from current audio features `[T, D]`.
    pub fn retrieve(
        &mut self,
        af: &[f32],
        t: usize,
        d: usize,
        vocab_pool: &[String],
        app: &str,
        lang: &str,
        top_k: usize,
    ) -> HarnessRetrieval {
        let mut tt_scores: HashMap<String, f32> = HashMap::new();
        let mut audio_matched: Vec<String> = Vec::new();
        let mut seen_matched: HashSet<String> = HashSet::new();

        if let Some(tt) = self.two_tower.as_mut() {
            let hits = tt.multiscale_hits(
                af,
                t,
                d,
                vocab_pool,
                &self.personal_tt,
                &[4, 6, 9],
                top_k.max(4),
                true,
            );
            for (term, sc) in hits {
                let k = term.to_lowercase();
                tt_scores.insert(k.clone(), sc);
                if seen_matched.insert(k) {
                    audio_matched.push(term);
                }
            }
        }

        let rag_hits = self.acoustic_rag.query_windows(af, t, d, top_k.max(4), 0.58);
        let mut rag_scores: HashMap<String, f32> = HashMap::new();
        for (term, sc) in rag_hits {
            let k = term.to_lowercase();
            rag_scores.insert(k.clone(), sc);
            if seen_matched.insert(k) {
                audio_matched.push(term);
            }
        }

        // Fuse candidates using online rank_w + FM
        let mut cand_terms: Vec<String> = Vec::new();
        let mut seen_cand: HashSet<String> = HashSet::new();
        for t_s in &audio_matched {
            if seen_cand.insert(t_s.to_lowercase()) {
                cand_terms.push(t_s.clone());
            }
        }
        for t_s in vocab_pool {
            if seen_cand.insert(t_s.to_lowercase()) {
                cand_terms.push(t_s.clone());
            }
        }

        let mut scored: Vec<(String, f32)> = Vec::with_capacity(cand_terms.len());
        for term in cand_terms {
            let k = term.to_lowercase();
            let tt_s = *tt_scores.get(&k).unwrap_or(&0.0);
            let rag_s = *rag_scores.get(&k).unwrap_or(&0.0);
            let audio_s = tt_s.max(rag_s);
            let n_conf = *self.confirm.get(&k).unwrap_or(&0) as f32;
            let hist_s = (n_conf / (n_conf + 3.0)).min(1.0);
            let explicit_prior = 1.0f32;

            let feats = self.fm.featurize(
                &term,
                tt_s,
                rag_s,
                hist_s,
                hist_s,
                if n_conf > 0.0 { 1.0 } else { 0.0 },
                true,
                app,
                lang,
                &self.prev_terms,
            );
            let fm_p = self.fm.predict_proba(&feats);

            let total = self.rank_w[0] * explicit_prior
                + self.rank_w[1] * audio_s
                + self.rank_w[2] * fm_p
                + self.rank_w[3] * hist_s;

            if audio_s > 0.0 || fm_p >= 0.52 {
                scored.push((term, total));
            }
        }

        scored.sort_by(|a, b| b.1.partial_cmp(&a.1).unwrap_or(std::cmp::Ordering::Equal));
        scored.truncate(top_k);

        let vocab_hints = scored.iter().map(|(t, _)| t.clone()).collect();
        HarnessRetrieval {
            vocab_hints,
            audio_matched_terms: audio_matched,
            scores: scored,
        }
    }

    /// Count-adaptive Empirical Bayes Pull + gentle Elastic Standard Phoneme Tether (Zero Hard-Drop).
    pub fn blend_accent_prototype(
        &mut self,
        af: &[f32],
        t: usize,
        d: usize,
        term: &str,
        is_correction: bool,
    ) {
        let Some(tt) = self.two_tower.as_mut() else {
            return;
        };
        let q_wins = tt.encode_audio_windows(af, t, d, 6, 3);
        if q_wins.is_empty() {
            return;
        }
        let k = term.trim().to_lowercase();
        let std_v = tt.encode_term(term);
        let cur_v = self.personal_tt.get(&k).cloned().unwrap_or_else(|| std_v.clone());

        // Pick best matching audio window for this term
        let mut best_q = &q_wins[0];
        let mut best_s = f32::NEG_INFINITY;
        for q in &q_wins {
            let s = dot(q, &cur_v);
            if s > best_s {
                best_s = s;
                best_q = q;
            }
        }

        let n_obs = *self.obs_count.get(&k).unwrap_or(&0) as f32;
        let obs_w = if is_correction { 2.0f32 } else { 1.0f32 };
        let alpha = (obs_w / (1.0 + n_obs + obs_w - 1.0)).clamp(0.12, 0.65);

        let mut next_v = vec![0.0f32; cur_v.len()];
        for i in 0..cur_v.len() {
            // Empirical Bayes pull + gentle elastic standard-phoneme tether (+0.08 * std_v)
            next_v[i] = (1.0 - alpha) * cur_v[i] + alpha * best_q[i] + 0.08 * std_v[i];
        }
        l2_normalize_in_place(&mut next_v);

        self.personal_tt.insert(k.clone(), next_v);
        *self.obs_count.entry(k.clone()).or_insert(0) += 1;
        *self.confirm.entry(k).or_insert(0) += if is_correction { 2 } else { 1 };
    }

    /// Contrastive Push: gently repel misheard prototype away from user's spoken audio window.
    pub fn push_away_misheard_prototype(
        &mut self,
        af: &[f32],
        t: usize,
        d: usize,
        misheard_term: &str,
        pos_term: &str,
    ) -> bool {
        let neg = misheard_term.trim();
        let pos = pos_term.trim();
        let neg_len = neg.chars().count();
        if !(2..=18).contains(&neg_len) || neg.split_whitespace().count() > 2 {
            return false;
        }
        let neg_k = neg.to_lowercase();
        let pos_k = pos.to_lowercase();
        if neg_k.is_empty() || neg_k == pos_k {
            return false;
        }

        let Some(tt) = self.two_tower.as_mut() else {
            return false;
        };
        let q_wins = tt.encode_audio_windows(af, t, d, 6, 3);
        if q_wins.is_empty() {
            return false;
        }
        let std_neg = tt.encode_term(neg);
        let v_pos = self
            .personal_tt
            .get(&pos_k)
            .cloned()
            .unwrap_or_else(|| tt.encode_term(pos));
        let v_neg = self
            .personal_tt
            .get(&neg_k)
            .cloned()
            .unwrap_or_else(|| std_neg.clone());

        let mut mid = vec![0.0f32; v_pos.len()];
        for i in 0..mid.len() {
            mid[i] = 0.5 * v_pos[i] + 0.5 * v_neg[i];
        }
        let mut best_q = &q_wins[0];
        let mut best_s = f32::NEG_INFINITY;
        for q in &q_wins {
            let s = dot(q, &mid);
            if s > best_s {
                best_s = s;
                best_q = q;
            }
        }

        let conf = *self.confirm.get(&neg_k).unwrap_or(&0) as f32;
        let beta = 0.25 / (1.0 + 0.5 * conf);
        let mut v_new = vec![0.0f32; v_neg.len()];
        for i in 0..v_new.len() {
            v_new[i] = v_neg[i] - beta * best_q[i] + 0.05 * std_neg[i];
        }
        l2_normalize_in_place(&mut v_new);
        self.personal_tt.insert(neg_k, v_new);
        true
    }

    /// Unified online learning update after an accepted utterance or user correction.
    #[allow(clippy::too_many_arguments)]
    pub fn learn(
        &mut self,
        af: &[f32],
        t: usize,
        d: usize,
        text: &str,
        target_terms: &[String],
        is_correction: bool,
        misheard_term: &str,
        app: &str,
        lang: &str,
    ) {
        for term in target_terms {
            let clean = term.trim();
            if clean.is_empty() {
                continue;
            }
            // 1. Positive Pull on Two-Tower personal prototype
            self.blend_accent_prototype(af, t, d, clean, is_correction);

            // 2. Syllable-proportional variable slicing into AcousticRAG + K=3 online K-means
            if let Some(vec) = extract_term_audio_vector(af, t, d, clean, text) {
                self.acoustic_rag
                    .add_vector(clean, vec, if is_correction { 1.5 } else { 1.0 });
            }

            // 3. FM positive 1-step
            let feats = self.fm.featurize(
                clean,
                0.7,
                0.7,
                0.5,
                1.0,
                if is_correction { 1.0 } else { 0.0 },
                true,
                app,
                lang,
                &self.prev_terms,
            );
            self.fm.update(&feats, 1.0, if is_correction { 1.5 } else { 1.0 });

            // 4. Contrastive Push if correction with misheard_term
            if is_correction && !misheard_term.trim().is_empty() {
                if self.push_away_misheard_prototype(af, t, d, misheard_term, clean) {
                    let neg_feats = self.fm.featurize(
                        misheard_term,
                        0.6,
                        0.0,
                        0.2,
                        0.5,
                        0.0,
                        false,
                        app,
                        lang,
                        &self.prev_terms,
                    );
                    self.fm.update(&neg_feats, 0.0, 1.0);
                }
            }
        }

        // Keep AcousticRAG bounded via Zero Hard-Drop K=3 online K-means
        self.acoustic_rag.consolidate(3);

        // Update recent context window
        for term in target_terms {
            let clean = term.trim();
            if !clean.is_empty() {
                self.prev_terms.push(clean.to_string());
            }
        }
        if self.prev_terms.len() > 12 {
            let drain_n = self.prev_terms.len() - 12;
            self.prev_terms.drain(0..drain_n);
        }
    }
}

/// Strip common Korean trailing particles from a token to compare stem phonetically.
fn split_ko_particle(token: &str) -> (&str, &str) {
    const PARTICLES: &[&str] = &[
        "에서는", "으로는", "이라고", "에서도", "으로", "에서", "에게", "한테", "부터", "까지",
        "처럼", "보다", "이랑", "하고", "은", "는", "이", "가", "을", "를", "의", "에", "로",
        "도", "만", "와", "과", "야",
    ];
    for p in PARTICLES {
        if let Some(stem) = token.strip_suffix(p) {
            if stem.chars().count() >= 2 {
                return (stem, p);
            }
        }
    }
    (token, "")
}

/// Audio-Phonetic Dual-Verified Post-Rescue:
/// Only replaces a Korean/split loanword span when:
///   1. Candidate term was ALREADY matched acoustically by Two-Tower / AcousticRAG, AND
///   2. `cross_script_similarity(spoken_span, candidate) >= 0.72`.
pub fn audio_verified_post_rescue(text: &str, audio_hits: &[String], min_sim: f32) -> (String, usize) {
    if text.trim().is_empty() || audio_hits.is_empty() {
        return (text.to_string(), 0);
    }
    let text_low = text.to_lowercase();
    let candidates: Vec<&String> = audio_hits
        .iter()
        .filter(|h| !h.trim().is_empty() && !text_low.contains(&h.to_lowercase()))
        .collect();
    if candidates.is_empty() {
        return (text.to_string(), 0);
    }

    let tokens: Vec<&str> = text.split_whitespace().collect();
    if tokens.is_empty() {
        return (text.to_string(), 0);
    }

    let mut out_tokens: Vec<String> = Vec::with_capacity(tokens.len());
    let mut rescued = 0usize;
    let mut i = 0usize;

    while i < tokens.len() {
        // 1. Check 2-word split loanword span first (e.g. "파이 토치" -> "PyTorch")
        let mut matched_two = false;
        if i + 1 < tokens.len() {
            let t1 = tokens[i];
            let (t2_stem, t2_part) = split_ko_particle(tokens[i + 1]);
            let merged = format!("{t1}{t2_stem}");
            let mut best_cand: Option<&str> = None;
            let mut best_sim = min_sim;
            for c in &candidates {
                let sim = phonetic_dual_sim(&merged, c);
                if sim >= best_sim {
                    best_sim = sim;
                    best_cand = Some(c.as_str());
                }
            }
            if let Some(c) = best_cand {
                out_tokens.push(format!("{c}{t2_part}"));
                rescued += 1;
                i += 2;
                matched_two = true;
            }
        }
        if matched_two {
            continue;
        }

        // 2. Check 1-word span (e.g. "파이토치를" -> "PyTorch를")
        let tok = tokens[i];
        let trimmed = tok.trim_end_matches(|c: char| matches!(c, '.' | ',' | '?' | '!' | ';'));
        let punct = &tok[trimmed.len()..];
        let (stem, part) = split_ko_particle(trimmed);

        let mut best_cand: Option<&str> = None;
        let mut best_sim = min_sim;
        if stem.chars().count() >= 2 {
            for c in &candidates {
                let sim = phonetic_dual_sim(stem, c);
                if sim >= best_sim {
                    best_sim = sim;
                    best_cand = Some(c.as_str());
                }
            }
        }
        if let Some(c) = best_cand {
            out_tokens.push(format!("{c}{part}{punct}"));
            rescued += 1;
        } else {
            out_tokens.push(tok.to_string());
        }
        i += 1;
    }

    (out_tokens.join(" "), rescued)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn post_rescue_replaces_phonetic_loanword_and_preserves_particle() {
        let hits = vec!["React".to_string(), "TypeScript".to_string(), "Supabase".to_string()];
        let (out, n) = audio_verified_post_rescue("오늘 리액트를 설치했어.", &hits, 0.72);
        assert_eq!(n, 1);
        assert_eq!(out, "오늘 React를 설치했어.");

        // 2-word split loanword span ("타입 스크립트를" -> "TypeScript를")
        let (out2, n2) = audio_verified_post_rescue("타입 스크립트를 쓰고 있어.", &hits, 0.72);
        assert_eq!(n2, 1);
        assert_eq!(out2, "TypeScript를 쓰고 있어.");

        // Non-matching Korean sentence must have 0 false positives
        let (clean_out, clean_n) =
            audio_verified_post_rescue("오늘 저녁 약속은 다음 주로 미루자.", &hits, 0.72);
        assert_eq!(clean_n, 0);
        assert_eq!(clean_out, "오늘 저녁 약속은 다음 주로 미루자.");
    }

    #[test]
    fn contrastive_push_respects_guardrails_and_attenuates() {
        let p = Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("../../training/idiolect-asr/checkpoints/qwen_two_tower_v0.3.npz");
        if !p.exists() {
            return;
        }
        let mut h = PersonalHarness::new();
        h.load_two_tower_npz(&p).expect("load npz");

        // Dummy 12x1024 audio features
        let af = vec![0.05f32; 12 * 1024];
        // Guardrail: reject >2 words
        assert!(!h.push_away_misheard_prototype(&af, 12, 1024, "긴 문장 단위 수정", "티모"));
        // Guardrail: reject same term
        assert!(!h.push_away_misheard_prototype(&af, 12, 1024, "티모", "티모"));
        // Valid 2-char Korean correction
        assert!(h.push_away_misheard_prototype(&af, 12, 1024, "팀호", "티모"));
        assert!(h.personal_tt.contains_key("팀호"));
    }
}
