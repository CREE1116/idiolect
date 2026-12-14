#ifndef IDIOLECT_MLX_H
#define IDIOLECT_MLX_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct IdiolectMlxEngine IdiolectMlxEngine;

/// Loads `model.safetensors`, `vocab.json`, and `merges.txt` from `model_dir_utf8`
/// directly onto Apple Silicon Metal GPU via libmlx (zero Python).
IdiolectMlxEngine* idiolect_mlx_load(const char* model_dir_utf8);

/// Destroys an engine created by `idiolect_mlx_load`.
void idiolect_mlx_free(IdiolectMlxEngine* engine);

/// Runs 16kHz mono float32 PCM through Whisper 128-mel + 18-layer AudioEncoder.
/// Writes `[out_frames * 1024]` float32 audio features into a newly allocated buffer
/// (caller frees with `idiolect_mlx_free_floats`).
/// This lets Rust `PersonalHarness` (`Two-Tower v0.3` + `AcousticRAG`) retrieve `vocab=` hints
/// before calling `idiolect_mlx_decode_features`.
float* idiolect_mlx_encode_audio(
    IdiolectMlxEngine* engine,
    const float* pcm_16k,
    size_t num_samples,
    size_t* out_frames
);

/// Frees a float buffer returned by `idiolect_mlx_encode_audio`.
void idiolect_mlx_free_floats(float* ptr);

/// Runs 28-layer 8-bit Qwen3 decoder with KV cache given precomputed `[num_frames * 1024]`
/// audio features, `language_utf8` (e.g. "Korean", "English", "Japanese", "Chinese"),
/// and optional `system_prompt_utf8` (e.g. "mode=clean | vocab=PyTorch, React Query").
/// Returns newly allocated UTF-8 transcript (caller frees with `idiolect_mlx_free_str`).
char* idiolect_mlx_decode_features(
    IdiolectMlxEngine* engine,
    const float* audio_features,
    size_t num_frames,
    const char* language_utf8,
    const char* system_prompt_utf8,
    int32_t max_tokens
);

/// Convenience 1-shot API: encodes PCM + decodes text in a single native call.
char* idiolect_mlx_transcribe(
    IdiolectMlxEngine* engine,
    const float* pcm_16k,
    size_t num_samples,
    const char* language_utf8,
    const char* system_prompt_utf8,
    int32_t max_tokens
);

/// Frees a UTF-8 string returned by `idiolect_mlx_decode_features` or `idiolect_mlx_transcribe`.
void idiolect_mlx_free_str(char* ptr);

/// Dynamically loads or clears a lightweight LoRA adapter safetensors file (e.g. `verbatim_lora.safetensors`).
/// Pass NULL or "" to disable LoRA (pure Clean mode). Returns 1 on success, 0 on failure.
int32_t idiolect_mlx_set_lora(IdiolectMlxEngine* engine, const char* lora_safetensors_utf8, float scale);

typedef struct IdiolectGecEngine IdiolectGecEngine;

/// Loads 8-bit MLX Korean BART GEC model (`model.safetensors`, `vocab.json`, `merges.txt`) on Metal GPU.
IdiolectGecEngine* idiolect_gec_load(const char* model_dir_utf8);

/// Destroys a GEC engine created by `idiolect_gec_load`.
void idiolect_gec_free(IdiolectGecEngine* gec);

/// Runs minimal Korean orthography & spacing refinement on `text_utf8` using 3-layer BART decoder.
/// Returns newly allocated UTF-8 string (caller frees with `idiolect_mlx_free_str`).
char* idiolect_gec_refine(IdiolectGecEngine* gec, const char* text_utf8, int32_t max_tokens);

#ifdef __cplusplus
}
#endif

#endif /* IDIOLECT_MLX_H */
