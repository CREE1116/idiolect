// Zero-Python Native C++20 MLX Inference Engine for Idiolect-ASR (Qwen3-ASR 0.6B 8-bit).
// Directly runs Apple Silicon Metal kernels via libmlx.dylib + mlx.metallib:
//   1. Whisper 128-mel Spectrogram (Slaney mel filterbank + GPU rfft)
//   2. 3-layer Conv2d + Sinusoidal PE + 18-layer AudioEncoder + Projector -> [T, 1024]
//   3. 28-layer 8-bit Qwen3 Decoder (GQA + QK-Norm + RoPE + SwiGLU + KV Cache)
//   4. Native Byte-Level BPE Tokenizer (`vocab.json` + `merges.txt`)

#include "idiolect_mlx.h"

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <iostream>
#include <limits>
#include <memory>
#include <sstream>
#include <string>
#include <unordered_map>
#include <utility>
#include <vector>

#include "mlx/mlx.h"

namespace mx = mlx::core;

namespace {

// Special token IDs for Qwen3-ASR 0.6B
constexpr int32_t TOK_ENDOFTEXT  = 151643;
constexpr int32_t TOK_IM_START   = 151644;
constexpr int32_t TOK_IM_END     = 151645;
constexpr int32_t TOK_AUDIO_START = 151669;
constexpr int32_t TOK_AUDIO_END   = 151670;
constexpr int32_t TOK_AUDIO_PAD   = 151676;
constexpr int32_t TOK_ASR_TEXT    = 151704;

// Model hyper-parameters (Idiolect-ASR 0.6B Global v0.8 8-bit)
constexpr int AUDIO_MEL_BINS = 128;
constexpr int AUDIO_D_MODEL = 896;
constexpr int AUDIO_HEADS = 14;
constexpr int AUDIO_HEAD_DIM = 64;
constexpr int AUDIO_LAYERS = 18;
constexpr int AUDIO_OUT_DIM = 1024;
constexpr int AUDIO_N_WINDOW = 50;
constexpr int AUDIO_N_WINDOW_INFER = 800;

constexpr int TEXT_HIDDEN = 1024;
constexpr int TEXT_HEADS = 16;
constexpr int TEXT_KV_HEADS = 8;
constexpr int TEXT_HEAD_DIM = 128;
constexpr int TEXT_LAYERS = 28;
constexpr float TEXT_RMS_EPS = 1e-6f;
constexpr float TEXT_ROPE_THETA = 1000000.0f;
constexpr int QUANT_GROUP = 64;
constexpr int QUANT_BITS = 8;

// ---------------------------------------------------------------------------
// Minimal GPT-2 Byte-Level BPE Tokenizer (vocab.json + merges.txt)
// ---------------------------------------------------------------------------
class QwenTokenizer {
public:
    bool load(const std::string& model_dir) {
        init_byte_maps();
        if (!load_vocab_json(model_dir + "/vocab.json")) return false;
        if (!load_merges_txt(model_dir + "/merges.txt")) return false;
        return true;
    }

    std::vector<int32_t> encode_text(const std::string& text) const {
        std::vector<int32_t> out;
        if (text.empty()) return out;

        // Split into simple UTF-8 whitespace/word chunks to keep BPE fast & faithful
        std::vector<std::string> chunks;
        size_t i = 0;
        while (i < text.size()) {
            size_t start = i;
            if (text[i] == '\n') {
                chunks.emplace_back("\n");
                i++;
                continue;
            }
            // Include optional single leading space with following word (GPT-2 BPE convention)
            if (text[i] == ' ' && i + 1 < text.size() && text[i + 1] != ' ' && text[i + 1] != '\n') {
                i++;
            }
            while (i < text.size() && text[i] != ' ' && text[i] != '\n') {
                // Keep ASCII punctuation separate if preceded by letters
                if (i > start + (text[start] == ' ' ? 1 : 0) && is_ascii_punct(text[i])) {
                    break;
                }
                i++;
                if (is_ascii_punct(text[i - 1])) break;
            }
            if (i == start) i++;
            chunks.push_back(text.substr(start, i - start));
        }

        for (const auto& chunk : chunks) {
            auto ids = bpe_encode_chunk(chunk);
            out.insert(out.end(), ids.begin(), ids.end());
        }
        return out;
    }

    std::string decode_tokens(const std::vector<int32_t>& ids) const {
        std::string byte_encoded;
        for (int32_t id : ids) {
            if (id == TOK_IM_END || id == TOK_ENDOFTEXT || id == TOK_IM_START ||
                id == TOK_AUDIO_START || id == TOK_AUDIO_END || id == TOK_AUDIO_PAD ||
                id == TOK_ASR_TEXT) {
                continue;
            }
            auto it = id_to_tok_.find(id);
            if (it != id_to_tok_.end()) {
                byte_encoded += it->second;
            }
        }
        return decode_byte_unicode(byte_encoded);
    }

private:
    std::string byte_to_unicode_[256];
    std::unordered_map<uint32_t, uint8_t> unicode_to_byte_;
    std::unordered_map<std::string, int32_t> tok_to_id_;
    std::unordered_map<int32_t, std::string> id_to_tok_;
    std::unordered_map<std::string, int32_t> bpe_ranks_;

    static bool is_ascii_punct(char c) {
        return (c >= '!' && c <= '/') || (c >= ':' && c <= '@') ||
               (c >= '[' && c <= '`') || (c >= '{' && c <= '~');
    }

    static std::string utf8_encode_cp(uint32_t cp) {
        std::string s;
        if (cp < 0x80) {
            s.push_back(static_cast<char>(cp));
        } else if (cp < 0x800) {
            s.push_back(static_cast<char>(0xC0 | (cp >> 6)));
            s.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
        } else if (cp < 0x10000) {
            s.push_back(static_cast<char>(0xE0 | (cp >> 12)));
            s.push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3F)));
            s.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
        } else {
            s.push_back(static_cast<char>(0xF0 | (cp >> 18)));
            s.push_back(static_cast<char>(0x80 | ((cp >> 12) & 0x3F)));
            s.push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3F)));
            s.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
        }
        return s;
    }

    void init_byte_maps() {
        bool direct[256] = {};
        for (int b = 33; b <= 126; ++b) direct[b] = true;
        for (int b = 161; b <= 172; ++b) direct[b] = true;
        for (int b = 174; b <= 255; ++b) direct[b] = true;
        uint32_t extra = 0;
        for (int b = 0; b < 256; ++b) {
            uint32_t cp = direct[b] ? static_cast<uint32_t>(b) : (256u + extra++);
            byte_to_unicode_[b] = utf8_encode_cp(cp);
            unicode_to_byte_[cp] = static_cast<uint8_t>(b);
        }
    }

    std::string decode_byte_unicode(const std::string& s) const {
        std::string out;
        out.reserve(s.size());
        size_t i = 0;
        while (i < s.size()) {
            unsigned char c = static_cast<unsigned char>(s[i]);
            uint32_t cp = 0;
            size_t len = 1;
            if ((c & 0x80) == 0) {
                cp = c;
            } else if ((c & 0xE0) == 0xC0 && i + 1 < s.size()) {
                cp = ((c & 0x1F) << 6) | (static_cast<unsigned char>(s[i + 1]) & 0x3F);
                len = 2;
            } else if ((c & 0xF0) == 0xE0 && i + 2 < s.size()) {
                cp = ((c & 0x0F) << 12) | ((static_cast<unsigned char>(s[i + 1]) & 0x3F) << 6) |
                     (static_cast<unsigned char>(s[i + 2]) & 0x3F);
                len = 3;
            } else if ((c & 0xF8) == 0xF0 && i + 3 < s.size()) {
                cp = ((c & 0x07) << 18) | ((static_cast<unsigned char>(s[i + 1]) & 0x3F) << 12) |
                     ((static_cast<unsigned char>(s[i + 2]) & 0x3F) << 6) |
                     (static_cast<unsigned char>(s[i + 3]) & 0x3F);
                len = 4;
            }
            auto it = unicode_to_byte_.find(cp);
            if (it != unicode_to_byte_.end()) {
                out.push_back(static_cast<char>(it->second));
            } else {
                out.append(s, i, len);
            }
            i += len;
        }
        return out;
    }

    static bool parse_json_string(const std::string& s, size_t& pos, std::string& out) {
        if (pos >= s.size() || s[pos] != '"') return false;
        pos++;
        out.clear();
        while (pos < s.size()) {
            char c = s[pos++];
            if (c == '"') return true;
            if (c == '\\' && pos < s.size()) {
                char e = s[pos++];
                switch (e) {
                    case '"': out.push_back('"'); break;
                    case '\\': out.push_back('\\'); break;
                    case '/': out.push_back('/'); break;
                    case 'b': out.push_back('\b'); break;
                    case 'f': out.push_back('\f'); break;
                    case 'n': out.push_back('\n'); break;
                    case 'r': out.push_back('\r'); break;
                    case 't': out.push_back('\t'); break;
                    case 'u': {
                        if (pos + 4 <= s.size()) {
                            uint32_t cp = static_cast<uint32_t>(std::stoul(s.substr(pos, 4), nullptr, 16));
                            pos += 4;
                            out += utf8_encode_cp(cp);
                        }
                        break;
                    }
                    default: out.push_back(e); break;
                }
            } else {
                out.push_back(c);
            }
        }
        return false;
    }

    bool load_vocab_json(const std::string& path) {
        std::ifstream f(path);
        if (!f) return false;
        std::ostringstream ss;
        ss << f.rdbuf();
        std::string data = ss.str();

        tok_to_id_.reserve(160000);
        id_to_tok_.reserve(160000);

        size_t pos = 0;
        while (pos < data.size() && data[pos] != '{') pos++;
        if (pos >= data.size()) return false;
        pos++;

        std::string key;
        while (pos < data.size()) {
            while (pos < data.size() && (data[pos] == ' ' || data[pos] == '\n' || data[pos] == '\r' || data[pos] == '\t' || data[pos] == ',')) pos++;
            if (pos >= data.size() || data[pos] == '}') break;
            if (!parse_json_string(data, pos, key)) break;
            while (pos < data.size() && data[pos] != ':') pos++;
            if (pos >= data.size()) break;
            pos++;
            while (pos < data.size() && (data[pos] == ' ' || data[pos] == '\t')) pos++;
            size_t num_start = pos;
            while (pos < data.size() && (data[pos] >= '0' && data[pos] <= '9')) pos++;
            if (pos > num_start) {
                int32_t id = std::stoi(data.substr(num_start, pos - num_start));
                tok_to_id_[key] = id;
                id_to_tok_[id] = key;
            }
        }
        return !tok_to_id_.empty();
    }

    bool load_merges_txt(const std::string& path) {
        std::ifstream f(path);
        if (!f) return false;
        std::string line;
        int32_t rank = 0;
        bpe_ranks_.reserve(160000);
        while (std::getline(f, line)) {
            if (line.empty() || line[0] == '#') continue;
            if (!line.empty() && line.back() == '\r') line.pop_back();
            bpe_ranks_[line] = rank++;
        }
        return true;
    }

    std::vector<int32_t> bpe_encode_chunk(const std::string& chunk) const {
        std::vector<std::string> word;
        word.reserve(chunk.size());
        for (unsigned char b : chunk) {
            word.push_back(byte_to_unicode_[b]);
        }

        while (word.size() > 1) {
            int32_t best_rank = std::numeric_limits<int32_t>::max();
            size_t best_idx = std::string::npos;
            for (size_t i = 0; i + 1 < word.size(); ++i) {
                std::string pair = word[i] + " " + word[i + 1];
                auto it = bpe_ranks_.find(pair);
                if (it != bpe_ranks_.end() && it->second < best_rank) {
                    best_rank = it->second;
                    best_idx = i;
                }
            }
            if (best_idx == std::string::npos) break;
            std::string merged = word[best_idx] + word[best_idx + 1];
            std::vector<std::string> next;
            next.reserve(word.size());
            size_t i = 0;
            while (i < word.size()) {
                if (i + 1 < word.size() && word[i] == word[best_idx] && word[i + 1] == word[best_idx + 1]) {
                    next.push_back(merged);
                    i += 2;
                } else {
                    next.push_back(word[i]);
                    i++;
                }
            }
            word = std::move(next);
        }

        std::vector<int32_t> ids;
        ids.reserve(word.size());
        for (const auto& tok : word) {
            auto it = tok_to_id_.find(tok);
            if (it != tok_to_id_.end()) {
                ids.push_back(it->second);
            }
        }
        return ids;
    }
};

// ---------------------------------------------------------------------------
// Whisper 128-Mel Spectrogram (Slaney scale, n_fft=400, hop=160, 16kHz)
// ---------------------------------------------------------------------------
mx::array build_slaney_mel_filters(int sr = 16000, int n_fft = 400, int n_mels = 128) {
    const int n_freqs = n_fft / 2 + 1; // 201
    auto hz_to_mel = [](double hz) -> double {
        const double f_sp = 200.0 / 3.0;
        const double min_log_hz = 1000.0;
        const double min_log_mel = min_log_hz / f_sp;
        const double logstep = std::log(6.4) / 27.0;
        if (hz >= min_log_hz) return min_log_mel + std::log(hz / min_log_hz) / logstep;
        return hz / f_sp;
    };
    auto mel_to_hz = [](double mel) -> double {
        const double f_sp = 200.0 / 3.0;
        const double min_log_hz = 1000.0;
        const double min_log_mel = min_log_hz / f_sp;
        const double logstep = std::log(6.4) / 27.0;
        if (mel >= min_log_mel) return min_log_hz * std::exp(logstep * (mel - min_log_mel));
        return f_sp * mel;
    };

    double mel_min = hz_to_mel(0.0);
    double mel_max = hz_to_mel(sr / 2.0);
    std::vector<double> mel_pts(n_mels + 2);
    for (int i = 0; i < n_mels + 2; ++i) {
        mel_pts[i] = mel_to_hz(mel_min + (mel_max - mel_min) * i / (n_mels + 1));
    }
    std::vector<double> fft_freqs(n_freqs);
    for (int i = 0; i < n_freqs; ++i) {
        fft_freqs[i] = (static_cast<double>(sr) / 2.0) * i / (n_freqs - 1);
    }

    // [n_freqs, n_mels]
    std::vector<float> fb(n_freqs * n_mels, 0.0f);
    for (int m = 0; m < n_mels; ++m) {
        double f_left = mel_pts[m];
        double f_center = mel_pts[m + 1];
        double f_right = mel_pts[m + 2];
        double enorm = 2.0 / (f_right - f_left);
        for (int k = 0; k < n_freqs; ++k) {
            double f = fft_freqs[k];
            double w = 0.0;
            if (f >= f_left && f <= f_center && f_center > f_left) {
                w = (f - f_left) / (f_center - f_left);
            } else if (f > f_center && f <= f_right && f_right > f_center) {
                w = (f_right - f) / (f_right - f_center);
            }
            fb[k * n_mels + m] = static_cast<float>(w * enorm);
        }
    }
    return mx::array(fb.data(), {n_freqs, n_mels}, mx::float32);
}

mx::array build_hann_window(int n_fft = 400) {
    std::vector<float> win(n_fft);
    constexpr double pi = 3.14159265358979323846;
    for (int i = 0; i < n_fft; ++i) {
        win[i] = static_cast<float>(0.5 - 0.5 * std::cos(2.0 * pi * i / n_fft));
    }
    return mx::array(win.data(), {n_fft}, mx::float32);
}

// Compute Whisper 128-mel spectrogram: returns [128, T_frames] float32
mx::array compute_mel_spectrogram(
    const float* pcm,
    size_t n_samples,
    const mx::array& mel_filters,
    const mx::array& hann_win
) {
    const int n_fft = 400;
    const int hop = 160;
    const int pad = n_fft / 2;

    // Ensure minimum 0.5s padding for very short clips
    size_t min_len = 8000;
    std::vector<float> wav(std::max(n_samples, min_len), 0.0f);
    if (n_samples > 0) std::memcpy(wav.data(), pcm, n_samples * sizeof(float));

    // Reflect padding on both ends (matching torch.stft / WhisperFeatureExtractor)
    std::vector<float> padded(wav.size() + 2 * pad);
    for (int i = 0; i < pad; ++i) {
        size_t idx = std::min(wav.size() - 1, static_cast<size_t>(pad - i));
        padded[i] = wav[idx];
    }
    std::memcpy(padded.data() + pad, wav.data(), wav.size() * sizeof(float));
    for (int i = 0; i < pad; ++i) {
        size_t idx = wav.size() > static_cast<size_t>(i + 2) ? (wav.size() - 2 - i) : 0;
        padded[pad + wav.size() + i] = wav[idx];
    }

    int n_frames = static_cast<int>((padded.size() - n_fft) / hop) + 1;
    // Whisper drops the last frame (stft[..., :-1])
    if (n_frames > 1) n_frames -= 1;

    std::vector<float> frames(static_cast<size_t>(n_frames) * n_fft);
    for (int f = 0; f < n_frames; ++f) {
        std::memcpy(frames.data() + static_cast<size_t>(f) * n_fft, padded.data() + f * hop, n_fft * sizeof(float));
    }

    auto x = mx::array(frames.data(), {n_frames, n_fft}, mx::float32);
    x = x * hann_win;
    auto spec = mx::fft::rfft(x, n_fft, -1); // [n_frames, 201] complex64
    auto mag = mx::abs(spec);
    auto power = mag * mag; // [n_frames, 201]
    auto mel = mx::matmul(power, mel_filters); // [n_frames, 128]
    auto log_mel = mx::log10(mx::maximum(mel, mx::array(1e-10f)));
    auto max_val = mx::max(log_mel);
    log_mel = mx::maximum(log_mel, max_val - mx::array(8.0f));
    log_mel = (log_mel + mx::array(4.0f)) / mx::array(4.0f);
    return mx::transpose(log_mel, {1, 0}); // [128, n_frames]
}

inline int floor_div_py(int a, int b) {
    int q = a / b;
    int r = a % b;
    if (r != 0 && ((r < 0) != (b < 0))) q -= 1;
    return q;
}

inline int get_feat_extract_output_len(int input_len) {
    int leave = input_len % 100;
    int feat = floor_div_py(leave - 1, 2) + 1;
    return floor_div_py(floor_div_py(feat - 1, 2), 2) + 1 + (input_len / 100) * 13;
}

inline mx::array gelu(const mx::array& x) {
    // Exact GELU: 0.5 * x * (1 + erf(x / sqrt(2)))
    return mx::array(0.5f, x.dtype()) * x *
           (mx::array(1.0f, x.dtype()) + mx::erf(x * mx::array(0.7071067811865475f, x.dtype())));
}

inline mx::array silu(const mx::array& x) {
    return x * mx::sigmoid(x);
}

inline mx::array linear_bf16(const mx::array& x, const mx::array& w, const mx::array* b = nullptr) {
    auto y = mx::matmul(x, mx::transpose(w));
    return b ? (y + *b) : y;
}

inline mx::array qlinear(
    const mx::array& x,
    const mx::array& w,
    const mx::array& s,
    const mx::array& b
) {
    return mx::quantized_matmul(x, w, s, b, true, QUANT_GROUP, QUANT_BITS);
}

} // namespace

struct IdiolectMlxEngine {
    std::unordered_map<std::string, mx::array> W;
    std::unordered_map<std::string, mx::array> lora_W;
    float lora_scale = 1.0f;
    std::string active_lora_path;
    QwenTokenizer tokenizer;
    mx::array mel_filters = mx::array(0.0f);
    mx::array hann_win = mx::array(0.0f);
    mx::array sin_pos_emb = mx::array(0.0f);

    const mx::array& get(const std::string& k) const {
        return W.at(k);
    }

    bool set_lora(const std::string& path, float scale) {
        if (path.empty()) {
            lora_W.clear();
            active_lora_path.clear();
            lora_scale = 1.0f;
            return true;
        }
        if (path == active_lora_path && std::abs(scale - lora_scale) < 1e-6f && !lora_W.empty()) {
            return true;
        }
        auto [arrays, meta] = mx::load_safetensors(path);
        std::unordered_map<std::string, mx::array> next;
        next.reserve(arrays.size());
        for (auto& [k, arr] : arrays) {
            std::string key = k;
            if (key.rfind("thinker.", 0) == 0) {
                key = key.substr(8);
            }
            if (key.rfind("layers.", 0) == 0) {
                key = "model." + key;
            }
            auto bf = mx::astype(arr, mx::bfloat16);
            mx::eval(bf);
            next.emplace(std::move(key), std::move(bf));
        }
        lora_W = std::move(next);
        lora_scale = scale;
        active_lora_path = path;
        return !lora_W.empty();
    }

    mx::array qlinear_lora(const mx::array& x, const std::string& key) const {
        auto y = qlinear(x, get(key + ".weight"), get(key + ".scales"), get(key + ".biases"));
        if (lora_W.empty()) return y;
        auto it_a = lora_W.find(key + ".lora_a");
        auto it_b = lora_W.find(key + ".lora_b");
        if (it_a != lora_W.end() && it_b != lora_W.end()) {
            auto delta = mx::matmul(mx::matmul(x, it_a->second), it_b->second);
            if (lora_scale != 1.0f) {
                delta = delta * mx::array(lora_scale, delta.dtype());
            }
            y = y + delta;
        }
        return y;
    }

    void init_sinusoidal_pos(int max_len = 1500, int channels = AUDIO_D_MODEL) {
        int half = channels / 2;
        double log_inc = std::log(10000.0) / (half - 1);
        std::vector<float> emb(static_cast<size_t>(max_len) * channels);
        for (int p = 0; p < max_len; ++p) {
            for (int c = 0; c < half; ++c) {
                double inv_ts = std::exp(-log_inc * c);
                double angle = p * inv_ts;
                emb[p * channels + c] = static_cast<float>(std::sin(angle));
                emb[p * channels + half + c] = static_cast<float>(std::cos(angle));
            }
        }
        sin_pos_emb = mx::array(emb.data(), {max_len, channels}, mx::float32);
        mx::eval(sin_pos_emb);
    }

    // AudioEncoder: 16kHz PCM -> [T_out, 1024] bfloat16 on GPU
    mx::array encode_audio_gpu(const float* pcm, size_t n_samples) const {
        auto mel = compute_mel_spectrogram(pcm, n_samples, mel_filters, hann_win); // [128, T]
        int feat_len = mel.shape(1);
        int chunk_size = AUDIO_N_WINDOW * 2; // 100
        int num_chunks = (feat_len + chunk_size - 1) / chunk_size;

        std::vector<int> chunk_lens;
        std::vector<mx::array> chunks;
        int max_chunk_len = 0;
        int pos = 0;
        for (int j = 0; j < num_chunks; ++j) {
            int clen = (j == num_chunks - 1) ? (feat_len - pos) : chunk_size;
            chunk_lens.push_back(clen);
            max_chunk_len = std::max(max_chunk_len, clen);
            chunks.push_back(mx::slice(mel, {0, pos}, {AUDIO_MEL_BINS, pos + clen}));
            pos += clen;
        }

        std::vector<mx::array> padded_chunks;
        for (int j = 0; j < num_chunks; ++j) {
            if (chunk_lens[j] < max_chunk_len) {
                padded_chunks.push_back(mx::pad(chunks[j], {{0, 0}, {0, max_chunk_len - chunk_lens[j]}}));
            } else {
                padded_chunks.push_back(chunks[j]);
            }
        }
        auto x = mx::stack(padded_chunks, 0); // [B, 128, max_chunk_len] float32 (matching mlx_audio)
        x = mx::expand_dims(x, -1); // [B, 128, T_c, 1] (NHWC for mx::conv2d)

        // 3x Conv2d(k=3, s=2, p=1) + GELU
        x = gelu(mx::conv2d(x, get("audio_tower.conv2d1.weight"), {2, 2}, {1, 1}) + get("audio_tower.conv2d1.bias"));
        x = gelu(mx::conv2d(x, get("audio_tower.conv2d2.weight"), {2, 2}, {1, 1}) + get("audio_tower.conv2d2.bias"));
        x = gelu(mx::conv2d(x, get("audio_tower.conv2d3.weight"), {2, 2}, {1, 1}) + get("audio_tower.conv2d3.bias"));

        int B = x.shape(0), F = x.shape(1), T_c = x.shape(2), C = x.shape(3);
        // transpose(0, 2, 3, 1) -> [B, T_c, C, F] -> reshape [B, T_c, C*F]
        x = mx::reshape(mx::transpose(x, {0, 2, 3, 1}), {B, T_c, C * F});
        x = linear_bf16(x, get("audio_tower.conv_out.weight"));

        auto pe = mx::slice(sin_pos_emb, {0, 0}, {T_c, AUDIO_D_MODEL});
        x = x + mx::expand_dims(pe, 0);

        // Concatenate valid frames from each chunk
        std::vector<mx::array> hidden_parts;
        int max_after_cnn = 0;
        for (int j = 0; j < num_chunks; ++j) {
            int vlen = get_feat_extract_output_len(chunk_lens[j]);
            max_after_cnn = std::max(max_after_cnn, vlen);
            auto slice_j = mx::slice(x, {j, 0, 0}, {j + 1, vlen, AUDIO_D_MODEL});
            hidden_parts.push_back(mx::squeeze(slice_j, 0));
        }
        auto h = mx::concatenate(hidden_parts, 0); // [seq_len, 896]
        int seq_len = h.shape(0);

        // Block attention mask for n_window_infer
        int window_after = max_after_cnn * (AUDIO_N_WINDOW_INFER / (AUDIO_N_WINDOW * 2));
        std::vector<float> mask_data(static_cast<size_t>(seq_len) * seq_len, -1e9f);
        for (int s = 0; s < seq_len; s += window_after) {
            int e = std::min(seq_len, s + window_after);
            for (int r = s; r < e; ++r) {
                for (int c = s; c < e; ++c) {
                    mask_data[static_cast<size_t>(r) * seq_len + c] = 0.0f;
                }
            }
        }
        auto mask = mx::array(mask_data.data(), {1, 1, seq_len, seq_len}, mx::float32);

        h = mx::expand_dims(h, 0); // [1, seq_len, 896]
        const float attn_scale = 1.0f / std::sqrt(static_cast<float>(AUDIO_HEAD_DIM));

        for (int l = 0; l < AUDIO_LAYERS; ++l) {
            std::string pfx = "audio_tower.layers." + std::to_string(l) + ".";
            auto res = h;
            auto hn = mx::fast::layer_norm(h, get(pfx + "self_attn_layer_norm.weight"), get(pfx + "self_attn_layer_norm.bias"), 1e-5f);
            auto q = linear_bf16(hn, get(pfx + "self_attn.q_proj.weight"), &get(pfx + "self_attn.q_proj.bias"));
            auto k = linear_bf16(hn, get(pfx + "self_attn.k_proj.weight"), &get(pfx + "self_attn.k_proj.bias"));
            auto v = linear_bf16(hn, get(pfx + "self_attn.v_proj.weight"), &get(pfx + "self_attn.v_proj.bias"));

            q = mx::transpose(mx::reshape(q, {1, seq_len, AUDIO_HEADS, AUDIO_HEAD_DIM}), {0, 2, 1, 3});
            k = mx::transpose(mx::reshape(k, {1, seq_len, AUDIO_HEADS, AUDIO_HEAD_DIM}), {0, 2, 1, 3});
            v = mx::transpose(mx::reshape(v, {1, seq_len, AUDIO_HEADS, AUDIO_HEAD_DIM}), {0, 2, 1, 3});

            auto attn = mx::fast::scaled_dot_product_attention(q, k, v, attn_scale, -1, "", mask);
            attn = mx::reshape(mx::transpose(attn, {0, 2, 1, 3}), {1, seq_len, AUDIO_D_MODEL});
            attn = linear_bf16(attn, get(pfx + "self_attn.out_proj.weight"), &get(pfx + "self_attn.out_proj.bias"));
            h = res + attn;

            res = h;
            hn = mx::fast::layer_norm(h, get(pfx + "final_layer_norm.weight"), get(pfx + "final_layer_norm.bias"), 1e-5f);
            auto ff = gelu(linear_bf16(hn, get(pfx + "fc1.weight"), &get(pfx + "fc1.bias")));
            ff = linear_bf16(ff, get(pfx + "fc2.weight"), &get(pfx + "fc2.bias"));
            h = res + ff;
        }

        h = mx::squeeze(h, 0);
        h = mx::fast::layer_norm(h, get("audio_tower.ln_post.weight"), get("audio_tower.ln_post.bias"), 1e-5f);
        h = gelu(linear_bf16(h, get("audio_tower.proj1.weight"), &get("audio_tower.proj1.bias")));
        h = linear_bf16(h, get("audio_tower.proj2.weight"), &get("audio_tower.proj2.bias"));
        h = mx::astype(h, mx::bfloat16);
        mx::eval(h);
        return h; // [seq_len, 1024] bfloat16
    }

    mx::array embed_lookup(const std::vector<int32_t>& ids) const {
        auto id_arr = mx::array(ids.data(), {static_cast<int>(ids.size())}, mx::int32);
        auto ew = mx::take(get("model.embed_tokens.weight"), id_arr, 0);
        auto es = mx::take(get("model.embed_tokens.scales"), id_arr, 0);
        auto eb = mx::take(get("model.embed_tokens.biases"), id_arr, 0);
        return mx::expand_dims(mx::dequantize(ew, es, eb, QUANT_GROUP, QUANT_BITS), 0); // [1, L, 1024]
    }

    std::vector<int32_t> build_prompt_ids(int num_audio_tokens, const std::string& language, const std::string& sys_prompt) const {
        std::vector<int32_t> ids;
        ids.reserve(num_audio_tokens + 64);

        auto push_text = [&](const std::string& s) {
            auto t = tokenizer.encode_text(s);
            ids.insert(ids.end(), t.begin(), t.end());
        };

        // <|im_start|>system\n{system_content}<|im_end|>\n
        ids.push_back(TOK_IM_START);
        push_text("system\n");
        if (!sys_prompt.empty()) {
            push_text(sys_prompt + "\n");
        }
        ids.push_back(TOK_IM_END);
        push_text("\n");

        // <|im_start|>user\n<|audio_start|><|audio_pad|>*N<|audio_end|><|im_end|>\n
        ids.push_back(TOK_IM_START);
        push_text("user\n");
        ids.push_back(TOK_AUDIO_START);
        for (int i = 0; i < num_audio_tokens; ++i) ids.push_back(TOK_AUDIO_PAD);
        ids.push_back(TOK_AUDIO_END);
        ids.push_back(TOK_IM_END);
        push_text("\n");

        // <|im_start|>assistant\nlanguage {lang}<asr_text>
        ids.push_back(TOK_IM_START);
        push_text("assistant\n");
        if (!language.empty()) {
            push_text("language " + language);
            ids.push_back(TOK_ASR_TEXT);
        }
        return ids;
    }

    // 28-layer 8-bit Qwen3 Decoder step with KV Cache
    mx::array decoder_forward(
        const mx::array& inputs_embeds,
        std::vector<mx::array>& k_cache,
        std::vector<mx::array>& v_cache,
        int offset
    ) const {
        auto h = inputs_embeds;
        int L = h.shape(1);
        const float attn_scale = 1.0f / std::sqrt(static_cast<float>(TEXT_HEAD_DIM));
        std::string mask_mode = (L > 1) ? "causal" : "";

        for (int l = 0; l < TEXT_LAYERS; ++l) {
            std::string pfx = "model.layers." + std::to_string(l) + ".";
            auto res = h;
            auto hn = mx::fast::rms_norm(h, get(pfx + "input_layernorm.weight"), TEXT_RMS_EPS);

            auto q = qlinear_lora(hn, pfx + "self_attn.q_proj");
            auto k = qlinear_lora(hn, pfx + "self_attn.k_proj");
            auto v = qlinear_lora(hn, pfx + "self_attn.v_proj");

            q = mx::reshape(q, {1, L, TEXT_HEADS, TEXT_HEAD_DIM});
            k = mx::reshape(k, {1, L, TEXT_KV_HEADS, TEXT_HEAD_DIM});
            v = mx::reshape(v, {1, L, TEXT_KV_HEADS, TEXT_HEAD_DIM});

            q = mx::fast::rms_norm(q, get(pfx + "self_attn.q_norm.weight"), TEXT_RMS_EPS);
            k = mx::fast::rms_norm(k, get(pfx + "self_attn.k_norm.weight"), TEXT_RMS_EPS);

            q = mx::transpose(q, {0, 2, 1, 3});
            k = mx::transpose(k, {0, 2, 1, 3});
            v = mx::transpose(v, {0, 2, 1, 3});

            q = mx::fast::rope(q, TEXT_HEAD_DIM, false, TEXT_ROPE_THETA, 1.0f, offset);
            k = mx::fast::rope(k, TEXT_HEAD_DIM, false, TEXT_ROPE_THETA, 1.0f, offset);

            if (offset == 0) {
                k_cache[l] = k;
                v_cache[l] = v;
            } else {
                k_cache[l] = mx::concatenate({k_cache[l], k}, 2);
                v_cache[l] = mx::concatenate({v_cache[l], v}, 2);
            }

            auto attn = mx::fast::scaled_dot_product_attention(q, k_cache[l], v_cache[l], attn_scale, -1, mask_mode);
            attn = mx::reshape(mx::transpose(attn, {0, 2, 1, 3}), {1, L, TEXT_HEADS * TEXT_HEAD_DIM});
            attn = qlinear_lora(attn, pfx + "self_attn.o_proj");
            h = res + attn;

            res = h;
            hn = mx::fast::rms_norm(h, get(pfx + "post_attention_layernorm.weight"), TEXT_RMS_EPS);
            auto gate = qlinear(hn, get(pfx + "mlp.gate_proj.weight"), get(pfx + "mlp.gate_proj.scales"), get(pfx + "mlp.gate_proj.biases"));
            auto up   = qlinear(hn, get(pfx + "mlp.up_proj.weight"),   get(pfx + "mlp.up_proj.scales"),   get(pfx + "mlp.up_proj.biases"));
            auto down = qlinear(silu(gate) * up, get(pfx + "mlp.down_proj.weight"), get(pfx + "mlp.down_proj.scales"), get(pfx + "mlp.down_proj.biases"));
            h = res + down;
        }

        h = mx::fast::rms_norm(h, get("model.norm.weight"), TEXT_RMS_EPS);
        // Only compute logits for the last token
        auto last_h = mx::slice(h, {0, L - 1, 0}, {1, L, TEXT_HIDDEN});
        return qlinear(last_h, get("model.embed_tokens.weight"), get("model.embed_tokens.scales"), get("model.embed_tokens.biases"));
    }

    std::string decode_from_features(
        const mx::array& af_bf16,
        const std::string& language,
        const std::string& sys_prompt,
        int max_tokens
    ) const {
        int n_audio = af_bf16.shape(0);
        auto prompt_ids = build_prompt_ids(n_audio, language, sys_prompt);
        auto embeds = embed_lookup(prompt_ids); // [1, P, 1024]

        // Splice audio features into <|audio_pad|> span
        int audio_start_pos = -1;
        for (size_t i = 0; i < prompt_ids.size(); ++i) {
            if (prompt_ids[i] == TOK_AUDIO_PAD) {
                audio_start_pos = static_cast<int>(i);
                break;
            }
        }
        if (audio_start_pos >= 0) {
            int P = static_cast<int>(prompt_ids.size());
            auto pre = mx::slice(embeds, {0, 0, 0}, {1, audio_start_pos, TEXT_HIDDEN});
            auto mid = mx::expand_dims(af_bf16, 0);
            auto post = mx::slice(embeds, {0, audio_start_pos + n_audio, 0}, {1, P, TEXT_HIDDEN});
            embeds = mx::concatenate({pre, mid, post}, 1);
        }

        std::vector<mx::array> k_cache(TEXT_LAYERS, mx::array(0.0f));
        std::vector<mx::array> v_cache(TEXT_LAYERS, mx::array(0.0f));

        auto logits = decoder_forward(embeds, k_cache, v_cache, 0);
        auto next_tok_arr = mx::argmax(mx::squeeze(logits), -1);
        mx::eval(next_tok_arr);

        int offset = static_cast<int>(prompt_ids.size());
        std::vector<int32_t> generated;
        generated.reserve(std::min(max_tokens, 256));

        int32_t cur_tok = next_tok_arr.item<int32_t>();
        int repeat_run = 0;
        int32_t prev_tok = -1;

        for (int step = 0; step < max_tokens; ++step) {
            if (cur_tok == TOK_IM_END || cur_tok == TOK_ENDOFTEXT) break;
            generated.push_back(cur_tok);

            // Lightweight anti-repetition safety guard
            if (cur_tok == prev_tok) {
                repeat_run++;
                if (repeat_run >= 10) break;
            } else {
                repeat_run = 0;
                prev_tok = cur_tok;
            }

            auto step_emb = embed_lookup({cur_tok});
            logits = decoder_forward(step_emb, k_cache, v_cache, offset);
            next_tok_arr = mx::argmax(mx::squeeze(logits), -1);
            mx::eval(next_tok_arr);
            cur_tok = next_tok_arr.item<int32_t>();
            offset += 1;
        }

        return tokenizer.decode_tokens(generated);
    }
};

// ---------------------------------------------------------------------------
// C-ABI Exports
// ---------------------------------------------------------------------------
extern "C" {

IdiolectMlxEngine* idiolect_mlx_load(const char* model_dir_utf8) {
    if (!model_dir_utf8) return nullptr;
    try {
        auto eng = std::make_unique<IdiolectMlxEngine>();
        std::string dir(model_dir_utf8);
        if (!eng->tokenizer.load(dir)) {
            std::cerr << "[idiolect-mlx] Failed to load tokenizer from " << dir << std::endl;
            return nullptr;
        }
        auto [weights, meta] = mx::load_safetensors(dir + "/model.safetensors");
        eng->W = std::move(weights);
        eng->mel_filters = build_slaney_mel_filters(16000, 400, AUDIO_MEL_BINS);
        eng->hann_win = build_hann_window(400);
        eng->init_sinusoidal_pos(1500, AUDIO_D_MODEL);
        mx::eval(eng->mel_filters);
        mx::eval(eng->hann_win);
        return eng.release();
    } catch (const std::exception& e) {
        std::cerr << "[idiolect-mlx] Load error: " << e.what() << std::endl;
        return nullptr;
    }
}

void idiolect_mlx_free(IdiolectMlxEngine* engine) {
    delete engine;
}

float* idiolect_mlx_encode_audio(
    IdiolectMlxEngine* engine,
    const float* pcm_16k,
    size_t num_samples,
    size_t* out_frames
) {
    if (!engine || !pcm_16k || num_samples == 0 || !out_frames) return nullptr;
    try {
        auto af = engine->encode_audio_gpu(pcm_16k, num_samples);
        auto af_f32 = mx::astype(af, mx::float32);
        mx::eval(af_f32);
        size_t frames = static_cast<size_t>(af_f32.shape(0));
        size_t total = frames * AUDIO_OUT_DIM;
        float* buf = static_cast<float*>(std::malloc(total * sizeof(float)));
        if (!buf) return nullptr;
        std::memcpy(buf, af_f32.data<float>(), total * sizeof(float));
        *out_frames = frames;
        return buf;
    } catch (const std::exception& e) {
        std::cerr << "[idiolect-mlx] Encode error: " << e.what() << std::endl;
        return nullptr;
    }
}

void idiolect_mlx_free_floats(float* ptr) {
    std::free(ptr);
}

char* idiolect_mlx_decode_features(
    IdiolectMlxEngine* engine,
    const float* audio_features,
    size_t num_frames,
    const char* language_utf8,
    const char* system_prompt_utf8,
    int32_t max_tokens
) {
    if (!engine || !audio_features || num_frames == 0) return nullptr;
    try {
        auto af = mx::astype(
            mx::array(audio_features, {static_cast<int>(num_frames), AUDIO_OUT_DIM}, mx::float32),
            mx::bfloat16
        );
        std::string lang = language_utf8 ? language_utf8 : "Korean";
        std::string sp = system_prompt_utf8 ? system_prompt_utf8 : "mode=clean";
        int mt = max_tokens > 0 ? max_tokens : 192;
        std::string text = engine->decode_from_features(af, lang, sp, mt);
        char* out = static_cast<char*>(std::malloc(text.size() + 1));
        if (!out) return nullptr;
        std::memcpy(out, text.c_str(), text.size() + 1);
        return out;
    } catch (const std::exception& e) {
        std::cerr << "[idiolect-mlx] Decode error: " << e.what() << std::endl;
        return nullptr;
    }
}

char* idiolect_mlx_transcribe(
    IdiolectMlxEngine* engine,
    const float* pcm_16k,
    size_t num_samples,
    const char* language_utf8,
    const char* system_prompt_utf8,
    int32_t max_tokens
) {
    if (!engine || !pcm_16k || num_samples == 0) return nullptr;
    try {
        auto af = engine->encode_audio_gpu(pcm_16k, num_samples);
        std::string lang = language_utf8 ? language_utf8 : "Korean";
        std::string sp = system_prompt_utf8 ? system_prompt_utf8 : "mode=clean";
        int mt = max_tokens > 0 ? max_tokens : 192;
        std::string text = engine->decode_from_features(af, lang, sp, mt);
        char* out = static_cast<char*>(std::malloc(text.size() + 1));
        if (!out) return nullptr;
        std::memcpy(out, text.c_str(), text.size() + 1);
        return out;
    } catch (const std::exception& e) {
        std::cerr << "[idiolect-mlx] Transcribe error: " << e.what() << std::endl;
        return nullptr;
    }
}

void idiolect_mlx_free_str(char* ptr) {
    std::free(ptr);
}

int32_t idiolect_mlx_set_lora(IdiolectMlxEngine* engine, const char* lora_safetensors_utf8, float scale) {
    if (!engine) return 0;
    try {
        std::string path = lora_safetensors_utf8 ? lora_safetensors_utf8 : "";
        return engine->set_lora(path, scale) ? 1 : 0;
    } catch (const std::exception& e) {
        std::cerr << "[idiolect-mlx] set_lora error: " << e.what() << std::endl;
        return 0;
    }
}

} // extern "C"
