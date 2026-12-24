// The few whisper.cpp calls the app needs, for lib/core/speech/malayalam.dart.
#include <cstdlib>
#include <cstring>
#include <string>

#include "whisper.h"

#if defined(_WIN32)
#define EXPORT extern "C" __declspec(dllexport)
#else
#define EXPORT extern "C" __attribute__((visibility("default")))
#endif

EXPORT void *convo_open(const char *path) {
    // whisper.cpp must never log what was said.
    whisper_log_set([](ggml_log_level, const char *, void *) {}, nullptr);
    auto params = whisper_context_default_params();
    params.use_gpu = false;
    return whisper_init_from_file_with_params(path, params);
}

/** What was said in up to 8 seconds, or null if that failed. Free it with convo_free. */
EXPORT char *convo_hear(void *context, const float *samples, int count, int threads) {
    auto *whisper = static_cast<whisper_context *>(context);
    auto params = whisper_full_default_params(WHISPER_SAMPLING_GREEDY);
    params.language = "ml";
    params.n_threads = threads;
    params.no_context = true;
    params.no_timestamps = true;
    params.print_progress = params.print_realtime = params.print_timestamps = params.print_special = false;
    params.greedy.best_of = 1;
    // It mistakes good Malayalam for a failure and would try each piece eight times.
    params.temperature_inc = 0;
    // The app has already found that this is speech.
    params.no_speech_thold = 1;
    // Looks at 15 seconds instead of 30: much faster, nearly as accurate. See docs/MODELS.md.
    params.audio_ctx = 768;
    if (whisper_full(whisper, params, samples, count) != 0) return nullptr;
    std::string text;
    for (int i = 0; i < whisper_full_n_segments(whisper); i++) text += whisper_full_get_segment_text(whisper, i);
    auto *out = static_cast<char *>(malloc(text.size() + 1));
    if (out) memcpy(out, text.c_str(), text.size() + 1);
    return out;
}

EXPORT void convo_free(char *text) { free(text); }

EXPORT void convo_close(void *context) { whisper_free(static_cast<whisper_context *>(context)); }
