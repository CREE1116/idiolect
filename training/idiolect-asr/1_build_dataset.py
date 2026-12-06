#!/usr/bin/env python3
"""
Step 1: Build balanced Korean + English + Ko-En Code-Switching dataset for Idiolect-ASR.

Sources (all open, gated=False on Hugging Face):
  1. amaai-lab/DisfluencySpeech   (real English disfluent speech -> clean Transcript C)
  2. DragonLine/ksponspeech       (real Korean spontaneous speech -> filler-cleaned + punctuated)
  3. kresnik/zeroth_korean        (real Korean clean speech anchor -> prevents spelling drift/over-deletion)
  4. Multi-voice Ko-En tech/work  (code-switching + vocab= context biasing + mode=structured toggle)

Usage:
  ./experiments/qwen3-asr-refine/.venv/bin/python training/idiolect-asr/1_build_dataset.py --scale v0.1
"""

import argparse
import json
import os
import random
import subprocess
import sys
from pathlib import Path

os.environ.setdefault("HF_HUB_DISABLE_XET", "1")

import librosa
import numpy as np
import soundfile as sf
from datasets import load_dataset

SCRIPT_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR))

from common import (
    apply_korean_smart_punctuation,
    clean_kspon_transcript,
    format_system_prompt,
    parse_kspon_orthographic,
)

DATA_DIR = SCRIPT_DIR / "data"
AUDIO_DIR = DATA_DIR / "audio"

SCALE_PRESETS = {
    "quick": {"en": 200, "kspon": 200, "zeroth": 160, "koen": 90, "eval_each": 12},
    "v0.1": {"en": 900, "kspon": 900, "zeroth": 700, "koen": 200, "eval_each": 20},
    "full": {"en": 3000, "kspon": 3000, "zeroth": 1800, "koen": 500, "eval_each": 40},
}

# ---------------------------------------------------------------------------
# Ko-En Code-Switching + vocab= Biasing Templates (Train Set A vs Disjoint Eval Set B)
# ---------------------------------------------------------------------------
KOEN_TRAIN_TERMS = [
    ("리액트 쿼리", "React Query"),
    ("타입스크립트", "TypeScript"),
    ("그래프큐엘", "GraphQL"),
    ("포스트그레스큐엘", "PostgreSQL"),
    ("테일윈드", "Tailwind"),
    ("도커", "Docker"),
    ("넥스트제이에스", "Next.js"),
    ("파이토치", "PyTorch"),
    ("레디스", "Redis"),
    ("바이트", "Vite"),
    ("스위프트유아이", "SwiftUI"),
    ("깃허브 액션", "GitHub Actions"),
    ("스트라이프", "Stripe"),
    ("버셀", "Vercel"),
    ("프리즈마", "Prisma"),
    ("몽고디비", "MongoDB"),
    ("파이어베이스", "Firebase"),
    ("엘라스틱서치", "Elasticsearch"),
    ("카프카", "Kafka"),
    ("테라폼", "Terraform"),
    ("젠킨스", "Jenkins"),
    ("노션", "Notion"),
    ("슬랙", "Slack"),
    ("피그마", "Figma"),
    ("풀리퀘스트", "PR"),
    ("에이피아이", "API"),
    ("제이슨", "JSON"),
    ("웹소켓", "WebSocket"),
    ("오쓰", "OAuth"),
    ("에스큐엘", "SQL"),
]

# Strictly unseen in training -> measures TRUE zero-shot vocab= generalization!
KOEN_UNSEEN_EVAL_TERMS = [
    ("수파베이스", "Supabase"),
    ("쿠버네티스", "Kubernetes"),
    ("패스트에이피아이", "FastAPI"),
    ("클라우드플레어", "Cloudflare"),
    ("앤트로픽", "Anthropic"),
    ("이디오렉트", "Idiolect"),
    ("랭체인", "LangChain"),
    ("주스탠드", "Zustand"),
]

KOEN_TEMPLATES = [
    ("어 {spoken} 설정이 음 자꾸 꼬이는 것 같아요", "{canon} 설정이 자꾸 꼬이는 것 같아요."),
    ("음 일단 {spoken} 쪽 로그를 어 먼저 확인해 볼게요", "{canon} 쪽 로그를 먼저 확인해 볼게요."),
    ("그냥 {spoken} 버전을 어 올려서 다시 빌드해 볼까요", "{canon} 버전을 올려서 다시 빌드해 볼까요?"),
    ("저기 {spoken} 문서가 음 어디에 정리되어 있나요", "{canon} 문서가 어디에 정리되어 있나요?"),
    ("어 {spoken} 연동 테스트가 음 생각보다 빠르게 끝났어요", "{canon} 연동 테스트가 생각보다 빠르게 끝났어요."),
    ("일단 {spoken} 에러 원인부터 어 찾아야 할 것 같아요", "{canon} 에러 원인부터 찾아야 할 것 같아요."),
    ("음 {spoken} 응답 속도가 어 예전보다 훨씬 빨라졌네요", "{canon} 응답 속도가 예전보다 훨씬 빨라졌네요."),
    ("그냥 {spoken} 코드는 어 내일 오전에 리뷰하시죠", "{canon} 코드는 내일 오전에 리뷰하시죠."),
]

# Self-repair + mode=structured (optional toggle) pairs
STRUCTURED_TRAIN_PAIRS = [
    (
        "어 오늘 할 일은 첫째 로그인 버그 수정하고 둘째 배포 스크립트 정리하고 셋째 회의록 공유하는 거예요",
        "- 로그인 버그 수정\n- 배포 스크립트 정리\n- 회의록 공유",
    ),
    (
        "음 준비물은 첫째 노트북 충전기 둘째 신분증 셋째 명함 챙겨오세요",
        "- 노트북 충전기\n- 신분증\n- 명함",
    ),
    (
        "어 회의 안건은 첫째 이번 주 스프린트 회고 둘째 다음 주 일정 조율 셋째 디자인 시안 검토입니다",
        "- 이번 주 스프린트 회고\n- 다음 주 일정 조율\n- 디자인 시안 검토",
    ),
    (
        "일단 확인해야 할 게 첫째 서버 메모리 사용량 둘째 데이터베이스 연결 수 셋째 에러 로그예요",
        "- 서버 메모리 사용량\n- 데이터베이스 연결 수\n- 에러 로그",
    ),
    (
        "어 내일 오전 열 시에 아니 다 지우고 내일 오후 두 시에 미팅 잡을게요",
        "내일 오후 두 시에 미팅 잡을게요.",
    ),
    (
        "음 이번 기능은 수요일까지 아니 다시 말할게요 금요일 오후까지 완료하겠습니다",
        "금요일 오후까지 완료하겠습니다.",
    ),
    (
        "어 장점은 첫째 속도가 빠르고 둘째 메모리를 적게 쓰고 셋째 오프라인에서도 된다는 점이에요",
        "- 속도가 빠름\n- 메모리를 적게 씀\n- 오프라인에서도 동작",
    ),
    (
        "일단 순서는 첫째 데이터 백업 둘째 마이그레이션 실행 셋째 서비스 재시작입니다",
        "1. 데이터 백업\n2. 마이그레이션 실행\n3. 서비스 재시작",
    ),
]

STRUCTURED_EVAL_PAIRS = [
    (
        "어 오늘 체크할 항목은 첫째 API 응답 시간 둘째 캐시 적중률 셋째 오류율이에요",
        "- API 응답 시간\n- 캐시 적중률\n- 오류율",
    ),
    (
        "음 화요일 오전에 아니 다 취소하고 목요일 오후 세 시에 만나죠",
        "목요일 오후 세 시에 만나죠.",
    ),
]


def discover_korean_voices() -> list[str]:
    out = subprocess.check_output(["say", "-v", "?"], text=True)
    voices = []
    for line in out.splitlines():
        if "ko_KR" in line:
            name = line.split("ko_KR")[0].strip()
            if name and name not in voices:
                voices.append(name)
    if not voices:
        raise RuntimeError("No ko_KR macOS voices found")
    # Put Yuna first if available
    if "Yuna" in voices:
        voices.remove("Yuna")
        voices.insert(0, "Yuna")
    return voices


def synthesize_tts(text: str, wav_path: Path, voice: str) -> None:
    if wav_path.exists():
        return
    aiff = wav_path.with_suffix(".aiff")
    subprocess.run(["say", "-v", voice, "-o", str(aiff), text], check=True)
    subprocess.run(
        ["ffmpeg", "-y", "-loglevel", "error", "-i", str(aiff), "-ar", "16000", "-ac", "1", str(wav_path)],
        check=True,
    )
    aiff.unlink(missing_ok=True)


def save_wav_16k(arr: np.ndarray, sr: int, path: Path) -> float:
    arr = np.asarray(arr, dtype=np.float32)
    if arr.ndim > 1:
        arr = arr.mean(axis=-1)
    if sr != 16000:
        arr = librosa.resample(arr, orig_sr=sr, target_sr=16000)
    sf.write(str(path), arr, 16000)
    return round(len(arr) / 16000.0, 2)


def collect_disfluency_english(n_train: int, n_eval: int) -> tuple[list[dict], list[dict]]:
    print(f"[1/4] Streaming amaai-lab/DisfluencySpeech (target train={n_train}, eval={n_eval})...")
    ds = load_dataset("amaai-lab/DisfluencySpeech", split="train", streaming=True)
    total_need = n_train + n_eval
    need_clean = max(10, int(total_need * 0.15))
    need_disf = total_need - need_clean
    disf, clean = [], []

    for idx, ex in enumerate(ds):
        raw_a = (ex.get("transcript_a") or "").strip()
        clean_c = (ex.get("transcript_c") or "").strip()
        if not raw_a or not clean_c or len(clean_c) < 6:
            continue
        arr = ex["audio"]["array"]
        sr = int(ex["audio"]["sampling_rate"])
        dur = len(arr) / sr
        if dur < 1.0 or dur > 14.0:
            continue

        is_clean = raw_a.lower() == clean_c.lower()
        if is_clean and len(clean) >= need_clean:
            continue
        if (not is_clean) and len(disf) >= need_disf:
            continue

        wav = AUDIO_DIR / f"en_disf_{idx:06d}.wav"
        if not wav.exists():
            dur = save_wav_16k(arr, sr, wav)

        item = {
            "id": wav.stem,
            "source": "disfluency_en",
            "language": "English",
            "mode": "clean",
            "vocab": [],
            "system_prompt": format_system_prompt("clean"),
            "audio_path": str(wav),
            "raw_text": raw_a,
            "clean_text": clean_c,
            "rejected_text": raw_a if not is_clean else "",
            "is_clean_control": is_clean,
            "duration_s": round(dur, 2),
        }
        (clean if is_clean else disf).append(item)
        if len(disf) >= need_disf and len(clean) >= need_clean:
            break

    n_eval_clean = max(2, int(n_eval * 0.2))
    n_eval_disf = n_eval - n_eval_clean
    eval_items = disf[:n_eval_disf] + clean[:n_eval_clean]
    train_items = disf[n_eval_disf:] + clean[n_eval_clean:]
    print(f"      -> English Disfluency: train={len(train_items)}, eval={len(eval_items)}")
    return train_items, eval_items


def collect_ksponspeech(n_train: int, n_eval: int) -> tuple[list[dict], list[dict]]:
    print(f"[2/4] Streaming DragonLine/ksponspeech (target train={n_train}, eval={n_eval})...")
    ds = load_dataset("DragonLine/ksponspeech", split="train", streaming=True)
    total_need = n_train + n_eval
    need_clean = max(10, int(total_need * 0.2))
    need_disf = total_need - need_clean
    disf, clean = [], []

    for idx, ex in enumerate(ds):
        raw_field = ex.get("transcripts") or ex.get("text") or ""
        raw_spoken = parse_kspon_orthographic(raw_field)
        if len(raw_spoken) < 6 or len(raw_spoken) > 120:
            continue
        cleaned = clean_kspon_transcript(raw_spoken)
        if len(cleaned) < 4:
            continue

        arr = ex["audio"]["array"]
        sr = int(ex["audio"]["sampling_rate"])
        dur = len(arr) / sr
        if dur < 1.2 or dur > 12.0:
            continue

        is_disf = raw_spoken.rstrip(".?!") != cleaned.rstrip(".?!")
        if is_disf and len(disf) >= need_disf:
            continue
        if (not is_disf) and len(clean) >= need_clean:
            continue

        wav = AUDIO_DIR / f"ko_kspon_{idx:06d}.wav"
        if not wav.exists():
            dur = save_wav_16k(arr, sr, wav)

        item = {
            "id": wav.stem,
            "source": "ksponspeech_ko",
            "language": "Korean",
            "mode": "clean",
            "vocab": [],
            "system_prompt": format_system_prompt("clean"),
            "audio_path": str(wav),
            "raw_text": raw_spoken,
            "clean_text": cleaned,
            "rejected_text": raw_spoken if is_disf else "",
            "is_clean_control": not is_disf,
            "duration_s": round(dur, 2),
        }
        (disf if is_disf else clean).append(item)
        if len(disf) >= need_disf and len(clean) >= need_clean:
            break

    n_eval_clean = max(2, int(n_eval * 0.2))
    n_eval_disf = n_eval - n_eval_clean
    eval_items = disf[:n_eval_disf] + clean[:n_eval_clean]
    train_items = disf[n_eval_disf:] + clean[n_eval_clean:]
    print(f"      -> Korean KsponSpeech: train={len(train_items)}, eval={len(eval_items)}")
    return train_items, eval_items


def collect_zeroth_korean(n_train: int, n_eval: int) -> tuple[list[dict], list[dict]]:
    print(f"[3/4] Streaming kresnik/zeroth_korean (clean anchor train={n_train}, eval={n_eval})...")
    ds = load_dataset("kresnik/zeroth_korean", split="train", streaming=True)
    items = []
    total_need = n_train + n_eval

    for idx, ex in enumerate(ds):
        txt = (ex.get("text") or "").strip()
        if len(txt) < 8 or len(txt) > 110:
            continue
        arr = ex["audio"]["array"]
        sr = int(ex["audio"]["sampling_rate"])
        dur = len(arr) / sr
        if dur < 1.2 or dur > 12.0:
            continue

        wav = AUDIO_DIR / f"ko_zeroth_{idx:06d}.wav"
        if not wav.exists():
            dur = save_wav_16k(arr, sr, wav)

        clean_t = apply_korean_smart_punctuation(txt)
        items.append({
            "id": wav.stem,
            "source": "zeroth_ko_anchor",
            "language": "Korean",
            "mode": "clean",
            "vocab": [],
            "system_prompt": format_system_prompt("clean"),
            "audio_path": str(wav),
            "raw_text": txt,
            "clean_text": clean_t,
            "rejected_text": "",
            "is_clean_control": True,
            "duration_s": round(dur, 2),
        })
        if len(items) >= total_need:
            break

    eval_items = items[:n_eval]
    train_items = items[n_eval:]
    print(f"      -> Korean Zeroth Anchor: train={len(train_items)}, eval={len(eval_items)}")
    return train_items, eval_items


def build_koen_and_structured(n_train: int, rng: random.Random) -> tuple[list[dict], list[dict]]:
    voices = discover_korean_voices()
    print(f"[4/4] Synthesizing multi-voice Ko-En + vocab= + structured samples (voices={voices[:5]}...)...")

    train_items = []
    all_train_canons = [c for _, c in KOEN_TRAIN_TERMS]

    # Build diverse (term x template x voice) Ko-En training items
    combos = []
    for spoken, canon in KOEN_TRAIN_TERMS:
        for raw_tpl, clean_tpl in KOEN_TEMPLATES:
            combos.append((spoken, canon, raw_tpl, clean_tpl))
    rng.shuffle(combos)

    for i, (spoken, canon, raw_tpl, clean_tpl) in enumerate(combos[: max(1, n_train - len(STRUCTURED_TRAIN_PAIRS) * 2)]):
        voice = voices[i % len(voices)]
        raw_t = raw_tpl.format(spoken=spoken)
        clean_t = clean_tpl.format(canon=canon)
        wav = AUDIO_DIR / f"koen_train_{i:04d}.wav"
        synthesize_tts(raw_t, wav, voice)

        # 80% include target term + 2..4 distractors in vocab=; 20% empty vocab (teaches standalone Ko-En too)
        if rng.random() < 0.8:
            distractors = rng.sample([c for c in all_train_canons if c != canon], k=rng.randint(2, 4))
            vocab = [canon] + distractors
            rng.shuffle(vocab)
        else:
            vocab = []

        train_items.append({
            "id": wav.stem,
            "source": "koen_vocab_train",
            "language": "Korean",
            "mode": "clean",
            "vocab": vocab,
            "system_prompt": format_system_prompt("clean", vocab),
            "audio_path": str(wav),
            "raw_text": raw_t,
            "clean_text": clean_t,
            "rejected_text": raw_t,
            "is_clean_control": False,
        })

    # Structured mode training pairs (2 voices each)
    for i, (raw_t, clean_t) in enumerate(STRUCTURED_TRAIN_PAIRS):
        for v_idx in range(min(2, len(voices))):
            voice = voices[(i + v_idx) % len(voices)]
            wav = AUDIO_DIR / f"ko_struct_train_{i:03d}_v{v_idx}.wav"
            synthesize_tts(raw_t, wav, voice)
            train_items.append({
                "id": wav.stem,
                "source": "ko_structured",
                "language": "Korean",
                "mode": "structured",
                "vocab": [],
                "system_prompt": format_system_prompt("structured"),
                "audio_path": str(wav),
                "raw_text": raw_t,
                "clean_text": clean_t,
                "rejected_text": raw_t,
                "is_clean_control": False,
            })

    # Held-out UNSEEN vocab eval items (Term Set B) + structured eval items
    eval_items = []
    unseen_canons = [c for _, c in KOEN_UNSEEN_EVAL_TERMS]
    for i, (spoken, canon) in enumerate(KOEN_UNSEEN_EVAL_TERMS):
        raw_tpl, clean_tpl = KOEN_TEMPLATES[i % len(KOEN_TEMPLATES)]
        raw_t = raw_tpl.format(spoken=spoken)
        clean_t = clean_tpl.format(canon=canon)
        voice = voices[0]  # Yuna
        wav = AUDIO_DIR / f"koen_eval_unseen_{i:03d}.wav"
        synthesize_tts(raw_t, wav, voice)

        distractors = [c for c in unseen_canons if c != canon][:3]
        vocab = sorted([canon] + distractors)
        eval_items.append({
            "id": wav.stem,
            "source": "koen_unseen_vocab_eval",
            "language": "Korean",
            "mode": "clean",
            "vocab": vocab,
            "target_vocab": canon,
            "system_prompt": format_system_prompt("clean", vocab),
            "audio_path": str(wav),
            "raw_text": raw_t,
            "clean_text": clean_t,
            "rejected_text": raw_t,
            "is_clean_control": False,
        })

    for i, (raw_t, clean_t) in enumerate(STRUCTURED_EVAL_PAIRS):
        wav = AUDIO_DIR / f"ko_struct_eval_{i:03d}.wav"
        synthesize_tts(raw_t, wav, voices[0])
        eval_items.append({
            "id": wav.stem,
            "source": "ko_structured_eval",
            "language": "Korean",
            "mode": "structured",
            "vocab": [],
            "system_prompt": format_system_prompt("structured"),
            "audio_path": str(wav),
            "raw_text": raw_t,
            "clean_text": clean_t,
            "rejected_text": raw_t,
            "is_clean_control": False,
        })

    print(f"      -> Ko-En + Structured: train={len(train_items)}, eval={len(eval_items)}")
    return train_items, eval_items


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--scale", default="v0.1", choices=list(SCALE_PRESETS.keys()))
    parser.add_argument("--seed", type=int, default=42)
    args = parser.parse_args()

    cfg = SCALE_PRESETS[args.scale]
    rng = random.Random(args.seed)
    AUDIO_DIR.mkdir(parents=True, exist_ok=True)

    en_tr, en_ev = collect_disfluency_english(cfg["en"], cfg["eval_each"])
    ks_tr, ks_ev = collect_ksponspeech(cfg["kspon"], cfg["eval_each"])
    zr_tr, zr_ev = collect_zeroth_korean(cfg["zeroth"], max(10, cfg["eval_each"] // 2))
    ke_tr, ke_ev = build_koen_and_structured(cfg["koen"], rng)

    # Attach random distractor vocab= to 50% of Zeroth, 40% of KsponSpeech, and 30% of English
    # so the majority of vocab= examples are NEGATIVE controls (prevents forcing vocab hallucination!).
    all_train_canons = [c for _, c in KOEN_TRAIN_TERMS]
    for pool, prob in [(zr_tr, 0.50), (ks_tr, 0.40), (en_tr, 0.30)]:
        for item in pool:
            if rng.random() < prob:
                dist = rng.sample(all_train_canons, k=rng.randint(2, 5))
                item["vocab"] = dist
                item["system_prompt"] = format_system_prompt("clean", dist)

    # Also attach distractor vocab= to half of Zeroth eval items to measure anti-hallucination!
    eval_distractors = ["React Query", "Supabase", "Idiolect", "FastAPI", "Kubernetes"]
    for item in zr_ev[: len(zr_ev) // 2]:
        item["vocab"] = eval_distractors
        item["system_prompt"] = format_system_prompt("clean", eval_distractors)

    train_all = en_tr + ks_tr + zr_tr + ke_tr
    rng.shuffle(train_all)
    eval_all = en_ev + ks_ev + zr_ev + ke_ev

    manifest = {
        "scale": args.scale,
        "counts": {
            "train": len(train_all),
            "eval": len(eval_all),
            "by_source_train": {
                s: sum(1 for x in train_all if x["source"] == s)
                for s in sorted({x["source"] for x in train_all})
            },
            "by_source_eval": {
                s: sum(1 for x in eval_all if x["source"] == s)
                for s in sorted({x["source"] for x in eval_all})
            },
        },
        "train": train_all,
        "eval": eval_all,
    }
    manifest_path = DATA_DIR / f"manifest_{args.scale}.json"
    manifest_path.write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"\n[Done] Saved {manifest_path}")
    print(json.dumps(manifest["counts"], indent=2))
    os._exit(0)  # Clean fast exit without HF streaming thread teardown hang


if __name__ == "__main__":
    main()
