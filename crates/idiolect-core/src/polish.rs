use std::collections::HashSet;

use crate::codeswitch::{
    apply_code_switching, split_korean_particle, split_leading_trailing_punct, LexiconEntry,
};
use crate::json::{obj, str_arr, JsonValue};
use crate::profiles::{AppCategory, AppProfile, EndingTone};

#[derive(Debug, Clone)]
pub struct PolishReport {
    pub raw_text: String,
    pub cleaned_text: String,
    pub removed_fillers: Vec<String>,
    pub applied_repairs: Vec<String>,
    pub applied_terms: Vec<String>,
    pub app_category: AppCategory,
}

impl PolishReport {
    pub fn to_json(&self) -> JsonValue {
        obj(vec![
            ("raw_text", JsonValue::String(self.raw_text.clone())),
            ("cleaned_text", JsonValue::String(self.cleaned_text.clone())),
            ("removed_fillers", str_arr(&self.removed_fillers)),
            ("applied_repairs", str_arr(&self.applied_repairs)),
            ("applied_terms", str_arr(&self.applied_terms)),
            (
                "app_category",
                JsonValue::String(self.app_category.as_str().to_string()),
            ),
        ])
    }
}

const STANDALONE_FILLERS: &[&str] = &[
    "어", "어어", "어어어", "음", "으음", "음음", "흠", "으흠", "아", "아아", "그", "저", "저기",
    "인제", "에", "에에",
];

const HABIT_PHRASES: &[&[&str]] = &[
    &["그", "뭐냐"],
    &["그", "뭐지"],
    &["어", "뭐냐"],
    &["그러니까", "이제"],
    &["뭐랄까"],
    &["있잖아"],
    &["있잖아요"],
    &["말하자면"],
    &["어", "그러니까"],
];

const HALLUCINATION_PHRASES: &[&str] = &[
    "시청해주셔서 감사합니다",
    "시청해 주셔서 감사합니다",
    "구독과 좋아요",
    "자막 제공",
    "mbc 뉴스",
    "이상입니다 감사합니다",
];

const REPAIR_MARKERS_TWO: &[(&str, &str)] = &[
    ("아", "아니"),
    ("아", "맞다"),
    ("그게", "아니라"),
    ("아", "아니지"),
    ("아니", "그게"),
];

const REPAIR_MARKERS_ONE: &[&str] = &["아니", "아니지", "아니고", "말고", "정정"];

fn strip_ellipsis_and_punct(token: &str) -> String {
    token
        .trim_matches(|c: char| matches!(c, '.' | ',' | '~' | '!' | '?' | '…' | '"' | '\''))
        .to_string()
}

fn is_standalone_filler(token: &str, custom_fillers: &[String]) -> bool {
    let bare = strip_ellipsis_and_punct(token);
    if bare.is_empty() {
        return false;
    }
    let has_ellipsis = token.contains("...") || token.contains('…') || token.ends_with('~');
    // "아", "그", "저", "에" can be real pronouns/exclamations; remove them only if stretched or tagged as trailing pause,
    // OR remove pure vocalizations ("어", "음", "으음", "흠") directly when isolated.
    let pure_hesitation = matches!(bare.as_str(), "어" | "어어" | "어어어" | "음" | "으음" | "음음" | "흠" | "으흠");
    if pure_hesitation {
        return true;
    }
    if has_ellipsis && STANDALONE_FILLERS.contains(&bare.as_str()) {
        return true;
    }
    let lower = bare.to_ascii_lowercase();
    custom_fillers
        .iter()
        .any(|f| f.trim().to_ascii_lowercase() == lower)
}

fn is_mwo_interrogative_context(next_token: Option<&str>) -> bool {
    let Some(next) = next_token else {
        return true; // Trailing "뭐" -> keep to be safe
    };
    let (_, core, _) = split_leading_trailing_punct(next);
    // Interrogative/object uses of "뭐" (e.g. "뭐 먹었어", "뭐 할지", "뭐야", "뭐가", "뭐라고")
    let prefixes = [
        "먹", "하", "할", "해", "했", "보", "볼", "봤", "사", "살", "샀", "쓰", "쓸", "썼", "주",
        "줄", "줘", "있", "없", "야", "예", "이", "인", "일", "라", "가", "를", "은", "도", "만",
        "든", "지", "땜", "때문",
    ];
    prefixes.iter().any(|p| core.starts_with(p))
}

fn looks_like_repair_pair(left: &[String], right: &[String]) -> bool {
    if left.is_empty() || right.is_empty() {
        return false;
    }
    let l_last = left.last().map(|s| s.as_str()).unwrap_or("");
    let r_last = right.last().map(|s| s.as_str()).unwrap_or("");
    let (_, l_core, _) = split_leading_trailing_punct(l_last);
    let (_, r_core, _) = split_leading_trailing_punct(r_last);

    let (l_stem, l_part) = split_korean_particle(l_core);
    let (r_stem, r_part) = split_korean_particle(r_core);

    // Same particle or allomorphic particle pair (으로/로, 은/는, 이/가, 을/를)
    if !l_part.is_empty() && !r_part.is_empty() {
        let same_family = l_part == r_part
            || matches!(
                (l_part, r_part),
                ("으로", "로")
                    | ("로", "으로")
                    | ("은", "는")
                    | ("는", "은")
                    | ("이", "가")
                    | ("가", "이")
                    | ("을", "를")
                    | ("를", "을")
            );
        if same_family {
            return true;
        }
    }

    // Shared trailing unit/suffix (e.g. "두 시" / "세 시에", "2시" / "3시에", "대리님" / "과장님께")
    let unit_suffixes = ["시", "시에", "분", "개", "명", "번", "일", "월", "년", "원", "님", "님께", "님한테"];
    for u in unit_suffixes {
        if (l_core.ends_with(u) || l_stem.ends_with(u)) && (r_core.ends_with(u) || r_stem.ends_with(u)) {
            return true;
        }
    }

    // Both start with digits (e.g. "3개 말고 5개로")
    if l_core.chars().next().is_some_and(|c| c.is_ascii_digit())
        && r_core.chars().next().is_some_and(|c| c.is_ascii_digit())
    {
        return true;
    }

    // Same Korean number/time unit head (e.g., "두 시" vs "세 시에")
    let num_words = ["한", "두", "세", "네", "다섯", "여섯", "일곱", "여덟", "아홉", "열", "하나", "둘", "셋", "넷"];
    if left.len() >= 1
        && right.len() >= 1
        && num_words.contains(&strip_ellipsis_and_punct(&left[0]).as_str())
        && num_words.contains(&strip_ellipsis_and_punct(&right[0]).as_str())
    {
        return true;
    }

    // Same first token (e.g., "김 대리님" -> "김 과장님")
    if left.len() >= 2 && right.len() >= 2 && left[0] == right[0] {
        return true;
    }

    false
}

fn apply_self_repairs(tokens: Vec<String>) -> (Vec<String>, Vec<String>) {
    let mut toks = tokens;
    let mut repairs = Vec::new();
    let mut idx = 0;

    while idx < toks.len() {
        let mut marker_len = 0;
        let current_bare = strip_ellipsis_and_punct(&toks[idx]);

        if idx + 1 < toks.len() {
            let next_bare = strip_ellipsis_and_punct(&toks[idx + 1]);
            if REPAIR_MARKERS_TWO
                .iter()
                .any(|(a, b)| *a == current_bare && *b == next_bare)
            {
                marker_len = 2;
            }
        }
        if marker_len == 0 && REPAIR_MARKERS_ONE.contains(&current_bare.as_str()) && idx > 0 {
            marker_len = 1;
        }

        if marker_len == 0 {
            idx += 1;
            continue;
        }

        let after_start = idx + marker_len;
        if after_start >= toks.len() {
            idx += 1;
            continue;
        }

        // Try matching shortest symmetrical span (1..=3 tokens) before & after the marker.
        let max_left = idx.min(3);
        let max_right = (toks.len() - after_start).min(3);
        let mut matched: Option<(usize, usize)> = None;

        'search: for r_len in 1..=max_right {
            for l_len in 1..=max_left {
                let left_slice = &toks[idx - l_len..idx];
                let right_slice = &toks[after_start..after_start + r_len];
                if looks_like_repair_pair(left_slice, right_slice) {
                    matched = Some((l_len, r_len));
                    break 'search;
                }
            }
        }

        // Fallback: if marker is "아 맞다" or "그게 아니라" and left is a short 1-2 token clause before right
        if matched.is_none() && marker_len == 2 && current_bare == "그게" && idx >= 1 {
            let l_len = idx.min(2);
            let r_len = (toks.len() - after_start).min(2);
            matched = Some((l_len, r_len));
        }

        if let Some((l_len, r_len)) = matched {
            let left_text = toks[idx - l_len..idx].join(" ");
            let right_text = toks[after_start..after_start + r_len].join(" ");
            repairs.push(format!("{left_text} -> {right_text}"));

            let replace_start = idx - l_len;
            let mut next_toks = Vec::with_capacity(toks.len() - l_len - marker_len);
            next_toks.extend_from_slice(&toks[..replace_start]);
            next_toks.extend_from_slice(&toks[after_start..]);
            toks = next_toks;
            idx = replace_start + r_len;
        } else {
            idx += 1;
        }
    }

    (toks, repairs)
}

fn strip_hallucinations(text: &str) -> String {
    let mut out = text.trim().to_string();
    let lower = out.to_ascii_lowercase();
    for phrase in HALLUCINATION_PHRASES {
        if lower == *phrase {
            return String::new();
        }
        if let Some(pos) = lower.rfind(phrase) {
            if pos + phrase.len() >= lower.len().saturating_sub(2) {
                out = out[..pos].trim_end().to_string();
                break;
            }
        }
    }
    out
}

fn has_terminal_punct(tok: &str) -> bool {
    matches!(tok.chars().last(), Some('.' | '?' | '!' | '…' | ':' | ';'))
}

fn has_any_punct(tok: &str) -> bool {
    matches!(
        tok.chars().last(),
        Some('.' | '?' | '!' | ',' | '…' | ':' | ';')
    )
}

fn is_korean_question_clause(tokens: &[&str]) -> bool {
    let Some(&last) = tokens.last() else {
        return false;
    };
    let (_, core, _) = split_leading_trailing_punct(last);
    if core.is_empty() {
        return false;
    }

    const DIRECT_Q_ENDINGS: &[&str] = &[
        "나요", "까요", "을까요", "ㄹ까요", "인가요", "건가요", "는지요", "습니까", "입니까",
        "십니까", "을까", "는지", "인지", "아닌가", "아닌가요", "맞나", "맞나요", "맞죠",
        "되나", "되나요", "될까", "될까요", "있나", "있나요", "없나", "없나요", "어때",
        "어때요", "어떻죠", "가능해", "가능해요", "가능할까", "가능할까요", "뭐야",
        "뭔가요", "뭐지", "왜지", "어디야", "언제야", "않나요", "않을까", "않을까요",
        "아니에요",
    ];
    if DIRECT_Q_ENDINGS.iter().any(|e| core.ends_with(e)) {
        return true;
    }

    if matches!(core, "않아" | "않나" | "아니야") {
        if tokens.len() >= 2 {
            let (_, prev_core, _) = split_leading_trailing_punct(tokens[tokens.len() - 2]);
            if prev_core.ends_with('지')
                || prev_core.ends_with("수")
                || prev_core.ends_with("거")
                || prev_core == "이거"
            {
                return true;
            }
        }
    }

    const INTERROGATIVE_TOKENS: &[&str] = &[
        "뭐", "뭘", "무슨", "왜", "어떻게", "언제", "어디", "어디서", "누가", "누구", "몇",
        "얼마", "어떤", "어느",
    ];
    let has_interrogative = tokens.iter().any(|t| {
        let (_, c, _) = split_leading_trailing_punct(t);
        INTERROGATIVE_TOKENS.contains(&c)
    });
    if has_interrogative {
        const Q_COMPAT_ENDINGS: &[&str] = &[
            "지", "어", "아", "야", "요", "죠", "니", "냐", "는데", "거야", "거예요",
            "할지", "먹지", "갈지", "볼지", "쓸지", "인지", "돼", "돼요",
        ];
        if Q_COMPAT_ENDINGS.iter().any(|e| core.ends_with(e)) {
            return true;
        }
    }

    false
}

fn ends_with_finite_clause_ending(tok: &str) -> bool {
    let (_, core, _) = split_leading_trailing_punct(tok);
    const FINITE_ENDINGS: &[&str] = &[
        "다", "요", "죠", "니다", "어", "아", "네", "야", "지", "까", "나", "않아", "구만",
        "거든", "군", "구나",
    ];
    FINITE_ENDINGS.iter().any(|e| core.ends_with(e))
}

fn apply_smart_punctuation(text: &str, profile: &AppProfile) -> String {
    if !profile.smart_punctuation {
        return text.to_string();
    }

    let mut tokens: Vec<String> = text.split_whitespace().map(|s| s.to_string()).collect();
    if tokens.is_empty() {
        return text.to_string();
    }

    const SENTENCE_CONJUNCTIONS: &[&str] = &[
        "그리고",
        "근데",
        "그런데",
        "그래서",
        "하지만",
        "다만",
        "아니면",
        "또한",
        "게다가",
        "그러니까",
        "그래도",
    ];
    const DISCOURSE_OPENERS: &[&str] = &[
        "아니",
        "근데",
        "그런데",
        "사실",
        "참고로",
        "일단",
        "아무튼",
        "솔직히",
    ];
    const CONNECTIVE_COMMA_ENDINGS: &[&str] = &[
        "는데", "은데", "지만", "니까", "으니까", "면서", "으면서", "거든", "거든요",
        "려면", "으려면", "다면", "라면", "하면", "으면", "더라도", "는데도",
    ];

    // 1. Multi-sentence boundary splitting before Korean conjunctions
    let mut clause_ranges: Vec<(usize, usize)> = Vec::new();
    let mut clause_start = 0usize;
    let total = tokens.len();

    for i in 2..total {
        if total.saturating_sub(i) < 2 {
            break;
        }
        let (_, cur_core, _) = split_leading_trailing_punct(&tokens[i]);
        if SENTENCE_CONJUNCTIONS.contains(&cur_core)
            && !has_terminal_punct(&tokens[i - 1])
            && ends_with_finite_clause_ending(&tokens[i - 1])
        {
            let clause_refs: Vec<&str> = tokens[clause_start..i].iter().map(|s| s.as_str()).collect();
            let punct = if is_korean_question_clause(&clause_refs) {
                '?'
            } else {
                '.'
            };
            tokens[i - 1].push(punct);
            clause_ranges.push((clause_start, i));
            clause_start = i;
        }
    }
    clause_ranges.push((clause_start, total));

    // 2. Conservative discourse-opener & mid-clause commas + terminal question mark per clause
    for (c_idx, &(start, end)) in clause_ranges.iter().enumerate() {
        let len = end.saturating_sub(start);
        if len == 0 {
            continue;
        }

        // Discourse opener at clause head (e.g., "아니, ...")
        if len >= 4 && !has_any_punct(&tokens[start]) {
            let (_, head_core, _) = split_leading_trailing_punct(&tokens[start]);
            if DISCOURSE_OPENERS.contains(&head_core) {
                tokens[start].push(',');
            }
        }

        // Mid-clause connective comma (max 2 per clause, only for clauses >= 6 tokens)
        if len >= 6 {
            let mut commas_added = 0usize;
            for idx in (start + 2)..(end.saturating_sub(1)) {
                if commas_added >= 2 {
                    break;
                }
                if has_any_punct(&tokens[idx]) {
                    continue;
                }
                let (_, core, _) = split_leading_trailing_punct(&tokens[idx]);
                if CONNECTIVE_COMMA_ENDINGS.iter().any(|e| core.ends_with(e)) {
                    tokens[idx].push(',');
                    commas_added += 1;
                }
            }
        }

        // Final clause question mark (earlier clauses already received '.' or '?')
        if c_idx + 1 == clause_ranges.len() && !has_terminal_punct(&tokens[end - 1]) {
            let clause_refs: Vec<&str> = tokens[start..end].iter().map(|s| s.as_str()).collect();
            if is_korean_question_clause(&clause_refs) {
                tokens[end - 1].push('?');
            }
        }
    }

    tokens.join(" ")
}

fn apply_profile_formatting(mut text: String, profile: &AppProfile) -> String {
    text = text.trim().to_string();
    if text.is_empty() {
        return text;
    }

    if profile.ending_tone == EndingTone::Polite {
        if text.ends_with("해") {
            text.push('요');
        } else if text.ends_with("함") {
            text.pop();
            text.push_str("합니다");
        }
    }

    text = apply_smart_punctuation(&text, profile);

    if profile.append_period {
        let last = text.chars().last();
        let already_punctuated = matches!(last, Some('.' | '!' | '?' | '…' | ':' | ';'));
        if !already_punctuated {
            text.push('.');
        }
    }

    if profile.trailing_newline && !text.ends_with('\n') {
        text.push('\n');
    }

    text
}

pub fn deterministic_polish(
    raw_text: &str,
    profile: &AppProfile,
    lexicon: &[LexiconEntry],
    custom_fillers: &[String],
    polish_enabled: bool,
) -> PolishReport {
    let cleaned_hallucination = strip_hallucinations(raw_text);
    let raw_tokens: Vec<String> = cleaned_hallucination
        .split_whitespace()
        .map(|s| s.to_string())
        .collect();

    if raw_tokens.is_empty() {
        return PolishReport {
            raw_text: raw_text.to_string(),
            cleaned_text: String::new(),
            removed_fillers: Vec::new(),
            applied_repairs: Vec::new(),
            applied_terms: Vec::new(),
            app_category: profile.category,
        };
    }

    if !polish_enabled {
        // Off mode: still apply explicit personal dictionary exact terms if desired?
        // Plan says: Off mode omits refinement (raw recognition text or exact match term substitution).
        let (switched, applied_terms) = apply_code_switching(
            &raw_tokens,
            lexicon,
            profile.category,
            profile.prefer_english_tech_terms,
        );
        return PolishReport {
            raw_text: raw_text.to_string(),
            cleaned_text: switched.join(" "),
            removed_fillers: Vec::new(),
            applied_repairs: Vec::new(),
            applied_terms,
            app_category: profile.category,
        };
    }

    let mut removed_fillers = Vec::new();
    let mut after_fillers: Vec<String> = Vec::with_capacity(raw_tokens.len());
    let mut i = 0;
    let mut just_removed_filler = true; // true at clause start

    while i < raw_tokens.len() {
        // 1) Multi-word habit phrases
        let mut matched_phrase_len = 0;
        for phrase in HABIT_PHRASES {
            if i + phrase.len() <= raw_tokens.len() {
                let is_match = phrase.iter().enumerate().all(|(off, p)| {
                    strip_ellipsis_and_punct(&raw_tokens[i + off]) == *p
                });
                if is_match {
                    matched_phrase_len = phrase.len();
                    break;
                }
            }
        }
        if matched_phrase_len > 0 {
            let joined = raw_tokens[i..i + matched_phrase_len].join(" ");
            removed_fillers.push(joined);
            i += matched_phrase_len;
            just_removed_filler = true;
            continue;
        }

        let tok = &raw_tokens[i];
        let bare = strip_ellipsis_and_punct(tok);

        // 2) Context-aware "뭐"
        if bare == "뭐" {
            let remaining = raw_tokens.len().saturating_sub(i + 1);
            let next_tok = raw_tokens.get(i + 1).map(|s| s.as_str());
            if just_removed_filler && remaining >= 2 && !is_mwo_interrogative_context(next_tok) {
                removed_fillers.push(tok.clone());
                i += 1;
                just_removed_filler = true;
                continue;
            }
        }

        // 3) Standalone filler
        if is_standalone_filler(tok, custom_fillers) {
            removed_fillers.push(tok.clone());
            i += 1;
            just_removed_filler = true;
            continue;
        }

        // 4) Immediate stutter duplicate (e.g. "제가 제가" -> "제가")
        if let Some(prev) = after_fillers.last() {
            if strip_ellipsis_and_punct(prev) == bare && !bare.is_empty() && !bare.chars().all(|c| c.is_ascii_digit()) {
                removed_fillers.push(tok.clone());
                i += 1;
                continue;
            }
        }

        after_fillers.push(tok.clone());
        just_removed_filler = tok.ends_with(',') || tok.ends_with('.');
        i += 1;
    }

    // 5) Self-repair resolution
    let (after_repairs, applied_repairs) = apply_self_repairs(after_fillers);

    // 6) Code-switching & personal lexicon
    let (after_switch, applied_terms) = apply_code_switching(
        &after_repairs,
        lexicon,
        profile.category,
        profile.prefer_english_tech_terms,
    );

    let joined = after_switch.join(" ");
    let formatted = apply_profile_formatting(joined, profile);

    PolishReport {
        raw_text: raw_text.to_string(),
        cleaned_text: formatted,
        removed_fillers,
        applied_repairs,
        applied_terms,
        app_category: profile.category,
    }
}

/// Guardrail against LLM over-rewriting: ensures the refined text does not hallucinate
/// new essay content or delete core non-filler words from the deterministic baseline.
pub fn validate_llm_polish(baseline_cleaned: &str, llm_candidate: &str) -> bool {
    let base = baseline_cleaned.trim();
    let cand = llm_candidate.trim();
    if base.is_empty() || cand.is_empty() {
        return false;
    }

    let base_chars = base.chars().count() as f32;
    let cand_chars = cand.chars().count() as f32;
    let len_ratio = cand_chars / base_chars.max(1.0);
    if !(0.55..=1.35).contains(&len_ratio) {
        return false;
    }

    let base_tokens: Vec<String> = base
        .split_whitespace()
        .map(|t| strip_ellipsis_and_punct(t).to_ascii_lowercase())
        .filter(|t| !t.is_empty())
        .collect();
    if base_tokens.is_empty() {
        return true;
    }

    let cand_tokens: HashSet<String> = cand
        .split_whitespace()
        .map(|t| strip_ellipsis_and_punct(t).to_ascii_lowercase())
        .filter(|t| !t.is_empty())
        .collect();

    let kept = base_tokens
        .iter()
        .filter(|bt| {
            cand_tokens.contains(*bt)
                || cand_tokens
                    .iter()
                    .any(|ct| ct.contains(bt.as_str()) || bt.contains(ct.as_str()))
        })
        .count();

    let retention = kept as f32 / base_tokens.len() as f32;
    retention >= 0.65
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::codeswitch::default_seed_entries;
    use crate::profiles::default_profiles;

    fn code_profile() -> AppProfile {
        default_profiles()
            .into_iter()
            .find(|p| p.category == AppCategory::Code)
            .unwrap()
    }

    #[test]
    fn removes_fillers_and_context_mwo_while_preserving_interrogative_mwo() {
        let profile = code_profile();
        let lex = default_seed_entries();

        let r1 = deterministic_polish("어... 그 뭐냐 뭐 내일 보자", &profile, &lex, &[], true);
        assert_eq!(r1.cleaned_text, "내일 보자");

        let r2 = deterministic_polish("내일 점심에 뭐 먹지", &profile, &lex, &[], true);
        assert_eq!(r2.cleaned_text, "내일 점심에 뭐 먹지?");

        let r3 = deterministic_polish("어제 음악 들었어", &profile, &lex, &[], true);
        assert_eq!(r3.cleaned_text, "어제 음악 들었어");
    }

    #[test]
    fn restores_korean_smart_punctuation_and_respects_terminal_profile() {
        let code = code_profile();
        let lex = default_seed_entries();

        let r1 = deterministic_polish(
            "이거 앱별 스타일도 다르게 적용할 수 있지 않아 그리고 문장부호도 되면 좋겠는데 뭔가 잘 안 되는구만",
            &code,
            &lex,
            &[],
            true,
        );
        assert_eq!(
            r1.cleaned_text,
            "이거 앱별 스타일도 다르게 적용할 수 있지 않아? 그리고 문장부호도 되면 좋겠는데, 뭔가 잘 안 되는구만"
        );

        let r2 = deterministic_polish("아니 이거 녹음할 때 소리가 멈춰", &code, &lex, &[], true);
        assert_eq!(r2.cleaned_text, "아니, 이거 녹음할 때 소리가 멈춰");

        let term = default_profiles()
            .into_iter()
            .find(|p| p.category == AppCategory::Terminal)
            .unwrap();
        let r3 = deterministic_polish("어제 뭐 바뀐 거 없나", &term, &lex, &[], true);
        assert_eq!(r3.cleaned_text, "어제 뭐 바뀐 거 없나");
    }

    #[test]
    fn resolves_self_repair_time_and_tool_corrections() {
        let profile = code_profile();
        let lex = default_seed_entries();

        let r1 = deterministic_polish(
            "어... 그 뭐냐 내일 두 시 아니 세 시에 리액트로 풀리퀘스트 올릴게요",
            &profile,
            &lex,
            &[],
            true,
        );
        assert_eq!(r1.cleaned_text, "내일 세 시에 React로 PR 올릴게요");

        let r2 = deterministic_polish("슬랙으로 말고 메일로 보내줘", &profile, &lex, &[], true);
        assert_eq!(r2.cleaned_text, "메일로 보내줘");
    }

    #[test]
    fn blocks_llm_over_rewriting() {
        assert!(validate_llm_polish(
            "내일 세 시에 React로 PR 올릴게요",
            "내일 3시에 React로 PR 올릴게요."
        ));
        assert!(!validate_llm_polish(
            "내일 세 시에 회의",
            "안녕하세요 팀장님, 내일 오후 3시에 진행 예정인 주간 동기화 회의 관련하여 안건 전달드립니다."
        ));
    }
}
