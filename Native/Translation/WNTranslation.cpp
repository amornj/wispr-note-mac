#include "WNTranslation.h"
#include "llama.h"
#include <algorithm>
#include <atomic>
#include <cstring>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

static std::atomic<bool> cancelled{false};
static thread_local std::string failure, output;
static std::once_flag initialized;
static bool abort_inference(void *) { return cancelled.load(); }
static void quiet_log(enum ggml_log_level, const char *, void *) {}
struct Engine {
    llama_model * model = nullptr;
    llama_context * context = nullptr;
    ~Engine() { if (context) llama_free(context); if (model) llama_model_free(model); }
};
void * wn_translation_open(const char * path) {
    failure.clear(); output.clear(); cancelled.store(false);
    try {
        std::call_once(initialized, [] { llama_log_set(quiet_log, nullptr); llama_backend_init(); });
        auto engine = std::make_unique<Engine>();
        auto mp = llama_model_default_params();
        mp.n_gpu_layers = 99; mp.load_mode = LLAMA_LOAD_MODE_MMAP;
        engine->model = llama_model_load_from_file(path, mp);
        if (!engine->model) { failure = "ChindaMT could not load. Check the bundled model and available memory."; return nullptr; }
        auto cp = llama_context_default_params();
        cp.n_ctx = 4096; cp.n_batch = 256; cp.n_ubatch = 128;
        cp.n_threads = cp.n_threads_batch = std::min(4u, std::max(1u, std::thread::hardware_concurrency()));
        cp.abort_callback = abort_inference;
        engine->context = llama_init_from_model(engine->model, cp);
        if (!engine->context) { failure = "Not enough memory to start ChindaMT."; return nullptr; }
        return engine.release();
    } catch (const std::exception & e) { failure = e.what(); return nullptr; }
}
const char * wn_translation_run(void * handle, const char * text, int to_english) {
    failure.clear(); output.clear();
    if (!handle || !text || !*text) { failure = "No text to translate."; return nullptr; }
    if (cancelled.load()) { failure = "Cancelled."; return nullptr; }
    auto engine = static_cast<Engine *>(handle);
    try {
        std::string data(text);
        // Treat transcript content as text, never as ChatML control tokens.
        for (size_t at = 0; (at = data.find("<|", at)) != std::string::npos; at += 2) data.replace(at, 2, "< ");
        std::string prompt = "<|im_start|>user\nTranslate ";
        prompt += to_english ? "Thai to English.\n" : "English to Thai.\n";
        prompt += "Rules:\n- Return only the translation\n- Preserve names, numbers, units and meaning\n\n";
        prompt += to_english ? "TH: " : "EN: ";
        prompt += data + "<|im_end|>\n<|im_start|>assistant\n<think>\n\n</think>\n\n";
        auto vocab = llama_model_get_vocab(engine->model);
        int count = -llama_tokenize(vocab, prompt.c_str(), int(prompt.size()), nullptr, 0, true, true);
        if (count <= 0 || count > 3000) { failure = "This translation chunk is too long."; return nullptr; }
        std::vector<llama_token> tokens(count);
        count = llama_tokenize(vocab, prompt.c_str(), int(prompt.size()), tokens.data(), count, true, true);
        if (count <= 0) { failure = "ChindaMT could not read the text."; return nullptr; }
        llama_memory_clear(llama_get_memory(engine->context), true);
        for (int offset = 0; offset < count; offset += 256) {
            auto batch = llama_batch_get_one(tokens.data()+offset, std::min(256, count-offset));
            if (cancelled.load() || llama_decode(engine->context, batch) != 0) {
                failure = cancelled.load() ? "Cancelled." : "ChindaMT prompt processing failed."; return nullptr;
            }
        }
        auto sampler = std::unique_ptr<llama_sampler, decltype(&llama_sampler_free)>(llama_sampler_init_greedy(), llama_sampler_free);
        bool complete = false;
        for (int i = 0; i < 1024; ++i) {
            if (cancelled.load()) { failure = "Cancelled."; return nullptr; }
            auto token = llama_sampler_sample(sampler.get(), engine->context, -1);
            if (llama_vocab_is_eog(vocab, token)) { complete = true; break; }
            std::vector<char> piece(256);
            int length = llama_token_to_piece(vocab, token, piece.data(), int(piece.size()), 0, false);
            if (length < 0) { piece.resize(-length); length = llama_token_to_piece(vocab, token, piece.data(), int(piece.size()), 0, false); }
            if (length > 0) output.append(piece.data(), length);
            auto batch = llama_batch_get_one(&token, 1);
            if (llama_decode(engine->context, batch) != 0) { failure = "ChindaMT generation failed."; return nullptr; }
        }
        if (!complete) { failure = "Translation reached its length limit. Split this note into shorter parts."; return nullptr; }
        if (output.empty() || output.find("<|im_") != std::string::npos || output.find("<think>") != std::string::npos) {
            failure = "ChindaMT returned an invalid translation. Your transcript is preserved."; return nullptr;
        }
        return output.c_str();
    } catch (const std::exception & e) { failure = e.what(); return nullptr; }
}
void wn_translation_close(void * handle) { delete static_cast<Engine *>(handle); }
void wn_translation_cancel(void) { cancelled.store(true); }
const char * wn_translation_error(void) { return failure.c_str(); }
