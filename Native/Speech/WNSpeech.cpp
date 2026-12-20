#include "WNSpeech.h"
#include "whisper.h"
#include <algorithm>
#include <atomic>
#include <cmath>
#include <fstream>
#include <limits>
#include <string>
#include <thread>

static std::atomic<bool> cancelled{false};
static thread_local std::string failure;
static thread_local std::string output;
static bool abort_inference(void *) { return cancelled.load(); }
static void quiet_log(enum ggml_log_level, const char *, void *) {}

// Match the desktop's no_repeat_ngram_size=16, without rewriting mixed-language text.
static void no_repeat(whisper_context * ctx, whisper_state *, const whisper_token_data * tokens,
                      int n, float * logits, void *) {
    constexpr int length = 16;
    if (n < length - 1) return;
    for (int start = 0; start + length <= n; ++start) {
        bool equal = true;
        for (int j = 0; j < length - 1; ++j) {
            if (tokens[start+j].id != tokens[n-(length-1)+j].id) { equal = false; break; }
        }
        if (equal) {
            auto id = tokens[start+length-1].id;
            if (id >= 0 && id < whisper_n_vocab(ctx)) logits[id] = -std::numeric_limits<float>::infinity();
        }
    }
}

void * wn_speech_open(const char * path) {
    failure.clear(); output.clear(); cancelled.store(false);
    try {
        // Reject generic/tiny Whisper substitutions even if a file was renamed.
        int32_t header[12]{};
        std::ifstream input(path, std::ios::binary);
        input.read(reinterpret_cast<char *>(header), sizeof(header));
        if (!input || header[0] != 0x67676d6c || header[3] != 1280 || header[5] != 32 ||
            header[9] != 4 || header[10] != 128) {
            failure = "The bundled OpenThai model is missing or has the wrong architecture.";
            return nullptr;
        }
        whisper_log_set(quiet_log, nullptr);
        auto params = whisper_context_default_params();
        // Native macOS supports Metal while another application is in the foreground.
        params.use_gpu = true;
        auto ctx = whisper_init_from_file_with_params(path, params);
        if (!ctx) failure = "OpenThai could not load. Free memory and try again.";
        return ctx;
    } catch (const std::exception & e) { failure = e.what(); return nullptr; }
}

const char * wn_speech_decode(void * handle, const float * samples, int32_t count) {
    failure.clear(); output.clear();
    if (!handle || !samples || count <= 0 || count > 30 * WHISPER_SAMPLE_RATE) {
        failure = "Invalid audio chunk."; return nullptr;
    }
    if (cancelled.load()) { failure = "Cancelled."; return nullptr; }
    auto ctx = static_cast<whisper_context *>(handle);
    auto params = whisper_full_default_params(WHISPER_SAMPLING_GREEDY);
    params.n_threads = std::min(4u, std::max(1u, std::thread::hardware_concurrency()));
    params.language = "th"; // Thai mode preserves English words, as in the desktop app.
    params.translate = false;
    params.detect_language = false;
    params.no_context = true;
    params.no_timestamps = true;
    params.print_progress = false; params.print_realtime = false;
    params.print_timestamps = false; params.print_special = false;
    params.temperature = 0; params.temperature_inc = 0;
    params.greedy.best_of = 1;
    params.suppress_nst = true;
    params.abort_callback = abort_inference;
    params.logits_filter_callback = no_repeat;
    try {
        if (whisper_full(ctx, params, samples, count) != 0 || cancelled.load()) {
            failure = cancelled.load() ? "Cancelled." : "OpenThai could not transcribe this audio.";
            return nullptr;
        }
        for (int i = 0; i < whisper_full_n_segments(ctx); ++i) output += whisper_full_get_segment_text(ctx, i);
        return output.c_str();
    } catch (const std::exception & e) { failure = e.what(); return nullptr; }
}
void wn_speech_close(void * handle) { if (handle) whisper_free(static_cast<whisper_context *>(handle)); }
void wn_speech_cancel(void) { cancelled.store(true); }
const char * wn_speech_error(void) { return failure.c_str(); }
