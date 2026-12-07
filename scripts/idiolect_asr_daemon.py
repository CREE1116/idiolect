#!/usr/bin/env python3
"""
Dedicated Persistent MLX Runtime Daemon for Idiolect-ASR (Advanced Mode).

Design goals:
  - Single warm-loaded Qwen3-ASR MLX model in Unified Memory (no per-utterance cold start)
  - Accepts raw 16kHz Float32 PCM over loopback HTTP (127.0.0.1:18432)
  - Pads 0.22s silence before/after PCM to prevent first-syllable clipping
  - Applies Idiolect `system_prompt` (`mode=clean|structured | vocab=...`)
  - Clears Metal cache after every inference to prevent latency drift
  - Auto-unloads model after configurable idle timeout to save RAM
  - Silent Self-Improving Personal LoRA (r=4, ~2.2MB):
      * /capture_correction extracts anonymized audio_tower features and discards raw PCM immediately
      * /train_personal updates personal_lora.safetensors in ~15s and hot-reloads in place
      * Auto-trains silently in background once >= auto_train_threshold new corrections accumulate
"""

import argparse
import json
import math
import os
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import unquote

os.environ.setdefault("HF_HUB_DISABLE_XET", "1")

import mlx.core as mx
import mlx.nn as nn
import mlx.optimizers as optim
import numpy as np
import soundfile as sf
from huggingface_hub import snapshot_download
from mlx.utils import tree_flatten, tree_map
from mlx_audio.stt import load as load_stt
from mlx_lm.tuner.utils import linear_to_lora_layers

PERSONAL_LORA_CONFIG = {
    "rank": 4,
    "scale": 1.0,
    "dropout": 0.0,
    "keys": [
        "self_attn.q_proj",
        "self_attn.k_proj",
        "self_attn.v_proj",
        "self_attn.o_proj",
    ],
}


def format_system_prompt(mode: str, vocab_list: list[str]) -> str:
    parts = ["mode=clean"]
    cleaned = [v.strip() for v in vocab_list if v and v.strip()]
    if cleaned:
        parts.append("vocab=" + ", ".join(cleaned[:14]))
    return " | ".join(parts)


SUPPORTED_LANGUAGES = ("Korean", "English", "Japanese", "Chinese")


def _chmod_safe(path: Path, mode: int) -> None:
    try:
        os.chmod(path, mode)
    except OSError:
        pass


class MLXRuntimeState:
    def __init__(self, model_dir: str, personal_dir: str, idle_sleep_seconds: int = 300, auto_train_threshold: int = 8):
        self.lock = threading.Lock()
        self.model_dir = Path(model_dir)
        self.personal_dir = Path(personal_dir)
        self.samples_dir = self.personal_dir / "samples"
        self.adapter_path = self.personal_dir / "personal_lora.safetensors"
        self.state_path = self.personal_dir / "personal_state.json"
        self.personal_dir.mkdir(parents=True, exist_ok=True)
        self.samples_dir.mkdir(parents=True, exist_ok=True)
        _chmod_safe(self.personal_dir, 0o700)
        _chmod_safe(self.samples_dir, 0o700)

        self.idle_sleep_seconds = max(30, idle_sleep_seconds)
        self.auto_train_threshold = max(3, auto_train_threshold)
        self.model = None
        self.lora_attached = False
        self.last_used_at = time.monotonic()
        self.last_latency_ms = 0.0
        self.is_downloading = False
        self.download_error: str | None = None
        self.is_training_personal = False
        self._auto_retrained_for_model = ""
        self.personal_train_step = 0
        self.personal_train_total_steps = 0
        self.personal_train_loss = 0.0
        self.last_personal_error: str | None = None

        self._watchdog = threading.Thread(target=self._idle_loop, daemon=True)
        self._watchdog.start()

    def _read_personal_state(self) -> dict:
        if self.state_path.exists():
            try:
                return json.loads(self.state_path.read_text(encoding="utf-8"))
            except Exception:
                pass
        return {"trained_sample_count": 0, "last_trained_sample_id": "", "last_trained_at": ""}

    def _write_personal_state(self, data: dict) -> None:
        self.state_path.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding="utf-8")
        _chmod_safe(self.state_path, 0o600)

    def _list_sample_jsons(self) -> list[Path]:
        if not self.samples_dir.exists():
            return []
        return sorted(self.samples_dir.glob("*.json"))

    def _count_pending_samples(self, all_jsons: list[Path], pstate: dict, compatible: bool) -> int:
        if not compatible:
            return len(all_jsons)
        last_id = str(pstate.get("last_trained_sample_id", "") or "")
        if last_id:
            return sum(1 for jp in all_jsons if jp.stem > last_id)
        trained_cnt = int(pstate.get("trained_sample_count", 0))
        return max(0, len(all_jsons) - trained_cnt)

    def _idle_loop(self) -> None:
        while True:
            time.sleep(15)
            with self.lock:
                if (
                    self.model is not None
                    and not self.is_training_personal
                    and (time.monotonic() - self.last_used_at) > self.idle_sleep_seconds
                ):
                    self._unload_locked()

    def _unload_locked(self) -> None:
        self.model = None
        self.lora_attached = False
        try:
            mx.clear_cache()
        except Exception:
            pass

    def _attach_personal_lora_locked(self, load_existing: bool = True) -> None:
        if self.model is None:
            return
        if not self.lora_attached:
            self.model.freeze()
            linear_to_lora_layers(
                self.model.model,
                num_layers=len(self.model.model.layers),
                config=PERSONAL_LORA_CONFIG,
            )
            self.lora_attached = True
        if load_existing and self.adapter_path.exists():
            self.model.model.load_weights(str(self.adapter_path), strict=False)
            mx.eval(self.model.parameters())

    def _is_personal_lora_compatible(self) -> bool:
        if not self.adapter_path.exists():
            return False
        pstate = self._read_personal_state()
        return pstate.get("base_model") == self.model_dir.name

    def ensure_loaded_locked(self) -> None:
        if self.model is not None:
            return
        if not self.model_dir.exists():
            raise FileNotFoundError(f"Idiolect-ASR model not found at {self.model_dir}")
        t0 = time.perf_counter()
        self.model = load_stt(str(self.model_dir))
        self.lora_attached = False
        if self._is_personal_lora_compatible():
            self._attach_personal_lora_locked(load_existing=True)
            print(f"[IdiolectMLX] Loaded {self.model_dir.name} + personal_lora in {time.perf_counter() - t0:.2f}s", flush=True)
        else:
            if self.adapter_path.exists():
                print(
                    f"[IdiolectMLX] Skipping stale personal_lora trained for different base model (current={self.model_dir.name})",
                    flush=True,
                )
            print(f"[IdiolectMLX] Loaded {self.model_dir.name} in {time.perf_counter() - t0:.2f}s", flush=True)
            # Auto-retrain Personal LoRA in background when base model changes and saved user samples exist
            if (
                self._auto_retrained_for_model != self.model_dir.name
                and not self.is_training_personal
                and len(self._list_sample_jsons()) >= 3
            ):
                self._auto_retrained_for_model = self.model_dir.name
                print(
                    f"[IdiolectMLX] Auto-retraining Personal LoRA for new base model {self.model_dir.name}...",
                    flush=True,
                )
                threading.Thread(target=self._run_personal_lora_training, daemon=True).start()
        self.last_used_at = time.monotonic()

    def warmup(self, model_dir: str | None = None) -> dict:
        with self.lock:
            if model_dir and Path(model_dir) != self.model_dir:
                self._unload_locked()
                self.model_dir = Path(model_dir)
            t0 = time.perf_counter()
            self.ensure_loaded_locked()
            return {
                "ready": True,
                "model_loaded": True,
                "model_dir": str(self.model_dir),
                "personal_lora_active": self.lora_attached and self._is_personal_lora_compatible(),
                "load_ms": round((time.perf_counter() - t0) * 1000.0, 1),
            }

    def sleep(self) -> dict:
        with self.lock:
            self._unload_locked()
            return {"ready": True, "model_loaded": False}

    def status(self) -> dict:
        # Lock-free read of status scalars so /health responds immediately even while Personal LoRA is training!
        loaded = self.model is not None
        idle_s = int(max(0, time.monotonic() - self.last_used_at)) if loaded else 0
        all_jsons = self._list_sample_jsons()
        total_samples = len(all_jsons)
        pstate = self._read_personal_state()
        compatible = self._is_personal_lora_compatible()
        pending = self._count_pending_samples(all_jsons, pstate, compatible)
        return {
            "ready": True,
            "model_loaded": loaded,
            "model_exists": self.model_dir.exists(),
            "model_dir": str(self.model_dir),
            "last_latency_ms": round(self.last_latency_ms, 1),
            "idle_seconds": idle_s,
            "is_downloading": self.is_downloading,
            "download_error": self.download_error,
            "personal_sample_count": total_samples,
            "personal_pending_count": pending,
            "personal_lora_active": compatible,
            "is_training_personal": self.is_training_personal,
            "personal_train_step": self.personal_train_step,
            "personal_train_total_steps": self.personal_train_total_steps,
            "personal_train_loss": round(self.personal_train_loss, 4),
            "last_personal_train_at": pstate.get("last_trained_at", ""),
            "last_personal_error": self.last_personal_error,
        }

    def transcribe_pcm16k(self, pcm_bytes: bytes, language: str, mode: str, vocab_list: list[str]) -> dict:
        if not pcm_bytes or len(pcm_bytes) < 400:
            return {"text": "", "latency_ms": 0.0}

        audio = np.frombuffer(pcm_bytes, dtype="<f4").copy()
        if audio.size < 1600:
            return {"text": "", "latency_ms": 0.0}

        # Add 0.22s silence padding before/after to avoid first/last syllable clipping
        pad = np.zeros(int(16000 * 0.22), dtype=np.float32)
        padded = np.concatenate([pad, audio, pad])
        sys_prompt = format_system_prompt(mode, vocab_list)

        with self.lock:
            self.ensure_loaded_locked()
            self.last_used_at = time.monotonic()

            with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as tmp:
                tmp_path = tmp.name
            try:
                sf.write(tmp_path, padded, 16000)
                t0 = time.perf_counter()
                lang_arg = language if language in SUPPORTED_LANGUAGES else "Korean"
                out = self.model.generate(
                    tmp_path,
                    language=lang_arg,
                    system_prompt=sys_prompt,
                    temperature=0.0,
                    verbose=False,
                )
                ms = (time.perf_counter() - t0) * 1000.0
                text = (out.text if hasattr(out, "text") else str(out)).strip()
                self.last_latency_ms = ms
                self.last_used_at = time.monotonic()
                try:
                    mx.clear_cache()
                except Exception:
                    pass
                return {"text": text, "latency_ms": round(ms, 1), "system_prompt": sys_prompt}
            finally:
                Path(tmp_path).unlink(missing_ok=True)

    def capture_correction(self, pcm_bytes: bytes, corrected_text: str, language: str, mode: str, vocab_list: list[str]) -> dict:
        """Extract audio_tower feature tensors from temporary PCM and discard raw audio immediately (on-device 0600)."""
        corrected = corrected_text.strip()
        if not pcm_bytes or len(pcm_bytes) < 6400 or not corrected:
            return {"captured": False, "reason": "insufficient_audio_or_text"}

        audio = np.frombuffer(pcm_bytes, dtype="<f4").copy()
        if audio.size < 1600 or audio.size > 16000 * 25:
            return {"captured": False, "reason": "duration_out_of_range"}

        pad = np.zeros(int(16000 * 0.22), dtype=np.float32)
        padded = np.concatenate([pad, audio, pad])
        sys_prompt = format_system_prompt(mode, vocab_list)
        lang_arg = language if language in SUPPORTED_LANGUAGES else "Korean"

        should_auto_train = False
        with self.lock:
            self.ensure_loaded_locked()
            input_features, mask, num_audio_tokens = self.model._preprocess_audio(padded)
            audio_features = self.model.get_audio_features(input_features, mask)
            mx.eval(audio_features)
            feat_np = np.array(audio_features.astype(mx.float16))

            stamp = f"{int(time.time() * 1000)}"
            npy_path = self.samples_dir / f"{stamp}.npy"
            json_path = self.samples_dir / f"{stamp}.json"
            np.save(str(npy_path), feat_np)
            _chmod_safe(npy_path, 0o600)
            json_path.write_text(
                json.dumps(
                    {
                        "id": stamp,
                        "npy_file": npy_path.name,
                        "num_audio_tokens": int(num_audio_tokens),
                        "corrected_text": corrected,
                        "language": lang_arg,
                        "system_prompt": sys_prompt,
                        "created_at": time.strftime("%Y-%m-%d %H:%M:%S"),
                    },
                    ensure_ascii=False,
                    indent=2,
                ),
                encoding="utf-8",
            )
            _chmod_safe(json_path, 0o600)

            # Cap rolling buffer at 200 most recent personal samples
            all_jsons = self._list_sample_jsons()
            while len(all_jsons) > 200:
                old = all_jsons.pop(0)
                old.with_suffix(".npy").unlink(missing_ok=True)
                old.unlink(missing_ok=True)

            total = len(all_jsons)
            pstate = self._read_personal_state()
            pending = self._count_pending_samples(all_jsons, pstate, self._is_personal_lora_compatible())
            if pending >= self.auto_train_threshold and not self.is_training_personal:
                should_auto_train = True

            try:
                mx.clear_cache()
            except Exception:
                pass

        if should_auto_train:
            threading.Thread(target=self._run_personal_lora_training, daemon=True).start()

        return {
            "captured": True,
            "total_samples": total,
            "pending_samples": pending,
            "auto_train_triggered": should_auto_train,
        }

    def trigger_personal_training(self) -> dict:
        with self.lock:
            if self.is_training_personal:
                return {"started": False, "message": "이미 개인화 학습이 진행 중입니다."}
            sample_count = len(self._list_sample_jsons())
            if sample_count < 1:
                return {"started": False, "message": "학습할 수정 기록이 아직 없습니다."}

        threading.Thread(target=self._run_personal_lora_training, daemon=True).start()
        return {"started": True, "sample_count": sample_count}

    def _run_personal_lora_training(self) -> None:
        with self.lock:
            if self.is_training_personal:
                return
            self.is_training_personal = True
            self.last_personal_error = None

        t0 = time.perf_counter()
        try:
            with self.lock:
                self.ensure_loaded_locked()
                self._attach_personal_lora_locked(load_existing=self._is_personal_lora_compatible())

                jsons = self._list_sample_jsons()[-80:]  # Train on up to 80 most recent corrections
                if not jsons:
                    return

                tokenizer = self.model._tokenizer
                im_end_id = tokenizer.convert_tokens_to_ids("<|im_end|>")
                eos_id = int(im_end_id) if im_end_id is not None else sorted(self.model._eos_token_ids())[0]
                audio_token_id = self.model.config.audio_token_id

                examples = []
                for jp in jsons:
                    meta = json.loads(jp.read_text(encoding="utf-8"))
                    npy_p = self.samples_dir / meta["npy_file"]
                    if not npy_p.exists():
                        continue
                    af = mx.array(np.load(str(npy_p)))
                    p_ids_mx = self.model._build_prompt(
                        int(meta["num_audio_tokens"]),
                        language=meta.get("language", "Korean"),
                        system_prompt=meta.get("system_prompt") or None,
                    )
                    p_ids = [int(x) for x in np.array(p_ids_mx).flatten().tolist()]
                    t_ids = tokenizer.encode(meta["corrected_text"], add_special_tokens=False) + [eos_id]
                    full_ids = p_ids + t_ids
                    a_pos = [i for i, tid in enumerate(full_ids) if tid == audio_token_id]
                    examples.append({
                        "full_ids": mx.array([full_ids], dtype=mx.int32),
                        "af": af,
                        "a_pos": a_pos,
                        "p_len": len(p_ids),
                    })

                if not examples:
                    return

                model = self.model

                def loss_fn(decoder, ex: dict) -> mx.array:
                    full_ids = ex["full_ids"]
                    embeds = decoder.embed_tokens(full_ids)
                    af = ex["af"].astype(embeds.dtype)
                    a_pos = ex["a_pos"]
                    if a_pos:
                        start = a_pos[0]
                        n_rep = min(len(a_pos), af.shape[0])
                        end = start + n_rep
                        embeds = mx.concatenate([embeds[:, :start, :], af[:n_rep, :][None, :, :], embeds[:, end:, :]], axis=1)
                    hidden = decoder(inputs_embeds=embeds, cache=None)
                    logits = model.lm_head(hidden) if model.lm_head is not None else decoder.embed_tokens.as_linear(hidden)
                    p_len = ex["p_len"]
                    return nn.losses.cross_entropy(logits[0, p_len - 1 : -1, :], full_ids[0, p_len:], reduction="mean")

                loss_and_grad = nn.value_and_grad(model.model, loss_fn)
                epochs = 3
                grad_accum = min(4, len(examples))
                total_steps = max(1, math.ceil((len(examples) * epochs) / grad_accum))
                self.personal_train_step = 0
                self.personal_train_total_steps = total_steps
                self.personal_train_loss = 0.0
                optimizer = optim.AdamW(
                    learning_rate=optim.cosine_decay(3.0e-5, total_steps, end=5.0e-6),
                    weight_decay=0.01,
                )

                rng = np.random.default_rng(42)
                for _ in range(epochs):
                    order = rng.permutation(len(examples))
                    accum_grads = None
                    accum_cnt = 0
                    accum_loss = 0.0
                    for idx in order:
                        ex = examples[int(idx)]
                        loss, grads = loss_and_grad(model.model, ex)
                        mx.eval(loss, grads)
                        accum_loss += float(loss.item())
                        accum_grads = grads if accum_grads is None else tree_map(lambda a, b: a + b, accum_grads, grads)
                        accum_cnt += 1
                        if accum_cnt == grad_accum:
                            optimizer.update(model.model, tree_map(lambda g: g / grad_accum, accum_grads))
                            mx.eval(model.model.trainable_parameters(), optimizer.state)
                            self.personal_train_step += 1
                            self.personal_train_loss = accum_loss / grad_accum
                            accum_grads = None
                            accum_cnt = 0
                            accum_loss = 0.0
                    if accum_grads is not None:
                        optimizer.update(model.model, tree_map(lambda g: g / accum_cnt, accum_grads))
                        mx.eval(model.model.trainable_parameters(), optimizer.state)
                        self.personal_train_step += 1
                        self.personal_train_loss = accum_loss / accum_cnt

                weights = dict(tree_flatten(model.model.trainable_parameters()))
                mx.save_safetensors(str(self.adapter_path), weights)
                _chmod_safe(self.adapter_path, 0o600)
                self._write_personal_state({
                    "base_model": self.model_dir.name,
                    "trained_sample_count": len(self._list_sample_jsons()),
                    "last_trained_sample_id": jsons[-1].stem,
                    "last_trained_at": time.strftime("%Y-%m-%d %H:%M:%S"),
                    "last_train_seconds": round(time.perf_counter() - t0, 1),
                })
                self.last_used_at = time.monotonic()
                try:
                    mx.clear_cache()
                except Exception:
                    pass
                print(
                    f"[IdiolectMLX] Personal LoRA updated on {len(examples)} samples in {time.perf_counter() - t0:.1f}s -> {self.adapter_path.name}",
                    flush=True,
                )
        except Exception as exc:
            with self.lock:
                self.last_personal_error = str(exc)
            print(f"[IdiolectMLX] Personal LoRA training error: {exc}", flush=True)
        finally:
            with self.lock:
                self.is_training_personal = False

    def download_hf(self, repo_id: str, dest_dir: str) -> dict:
        with self.lock:
            if self.is_downloading:
                return {"started": False, "message": "이미 다운로드 중입니다."}
            self.is_downloading = True
            self.download_error = None

        def worker():
            try:
                target = Path(dest_dir)
                target.mkdir(parents=True, exist_ok=True)
                snapshot_download(repo_id=repo_id, local_dir=str(target))
                with self.lock:
                    self._unload_locked()
                    self.model_dir = target
                    self.is_downloading = False
            except Exception as exc:
                with self.lock:
                    self.download_error = str(exc)
                    self.is_downloading = False

        threading.Thread(target=worker, daemon=True).start()
        return {"started": True, "repo_id": repo_id, "dest_dir": dest_dir}


def make_handler(state: MLXRuntimeState):
    class Handler(BaseHTTPRequestHandler):
        def log_message(self, format, *args):
            pass

        def _send_json(self, code: int, payload: dict) -> None:
            raw = json.dumps(payload, ensure_ascii=False).encode("utf-8")
            self.send_response(code)
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Content-Length", str(len(raw)))
            self.end_headers()
            self.wfile.write(raw)

        def do_GET(self):
            if self.path == "/health":
                self._send_json(200, state.status())
            else:
                self._send_json(404, {"error": "not_found"})

        def do_POST(self):
            length = int(self.headers.get("Content-Length", "0") or "0")
            body = self.rfile.read(length) if length > 0 else b""

            try:
                if self.path == "/warmup":
                    payload = json.loads(body.decode("utf-8")) if body else {}
                    self._send_json(200, state.warmup(payload.get("model_dir")))
                elif self.path == "/sleep":
                    self._send_json(200, state.sleep())
                elif self.path == "/transcribe":
                    lang = unquote(self.headers.get("X-Language", "Korean"))
                    mode = unquote(self.headers.get("X-Mode", "clean"))
                    vocab_raw = unquote(self.headers.get("X-Vocab", ""))
                    vocab_list = [w.strip() for w in vocab_raw.split(",") if w.strip()] if vocab_raw else []
                    self._send_json(200, state.transcribe_pcm16k(body, lang, mode, vocab_list))
                elif self.path == "/capture_correction":
                    corrected = unquote(self.headers.get("X-Corrected-Text", ""))
                    lang = unquote(self.headers.get("X-Language", "Korean"))
                    mode = unquote(self.headers.get("X-Mode", "clean"))
                    vocab_raw = unquote(self.headers.get("X-Vocab", ""))
                    vocab_list = [w.strip() for w in vocab_raw.split(",") if w.strip()] if vocab_raw else []
                    self._send_json(200, state.capture_correction(body, corrected, lang, mode, vocab_list))
                elif self.path == "/train_personal":
                    self._send_json(200, state.trigger_personal_training())
                elif self.path == "/download":
                    payload = json.loads(body.decode("utf-8")) if body else {}
                    repo_id = payload.get("repo_id", "").strip()
                    dest_dir = payload.get("dest_dir", "").strip()
                    if not repo_id or not dest_dir:
                        self._send_json(400, {"error": "repo_id and dest_dir required"})
                        return
                    self._send_json(200, state.download_hf(repo_id, dest_dir))
                else:
                    self._send_json(404, {"error": "not_found"})
            except Exception as exc:
                self._send_json(500, {"error": str(exc)})

    return Handler


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--port", type=int, default=18432)
    parser.add_argument("--model-dir", required=True)
    parser.add_argument(
        "--personal-dir",
        default=str(Path.home() / "Library/Application Support/Idiolect/personal_lora"),
    )
    parser.add_argument("--idle-sleep", type=int, default=300)
    parser.add_argument("--auto-train-threshold", type=int, default=8)
    args = parser.parse_args()

    state = MLXRuntimeState(
        args.model_dir,
        personal_dir=args.personal_dir,
        idle_sleep_seconds=args.idle_sleep,
        auto_train_threshold=args.auto_train_threshold,
    )
    server = ThreadingHTTPServer(("127.0.0.1", args.port), make_handler(state))
    print(f"[IdiolectMLX] Daemon listening on http://127.0.0.1:{args.port} (model={args.model_dir})", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
