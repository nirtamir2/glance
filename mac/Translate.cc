// C boundary for the two C++ libraries. Called only from the translation queue.
#include <ctranslate2/translator.h>
#include <sentencepiece_processor.h>
#include <string>
#include <memory>
#include <list>
#include <algorithm>

namespace {
struct Engine {
    sentencepiece::SentencePieceProcessor source, target;
    ctranslate2::Translator model;
    // A single worker avoids waiting on a thread pool for each short
    // caption while the speech recognizer is also using the CPU.
    explicit Engine(const std::string &directory)
        : model(directory, ctranslate2::Device::CPU, ctranslate2::ComputeType::INT8,
                {0}, false, ctranslate2::ReplicaPoolConfig{1}) {
        if (!source.Load(directory + "/source.spm").ok() || !target.Load(directory + "/target.spm").ok())
            throw std::runtime_error("Tokenizer unavailable");
    }
    std::string translate(const char *text, const char *prefix, bool final) {
        auto tokens = source.EncodeAsPieces(text);
        if (prefix && *prefix) tokens.insert(tokens.begin(), prefix);
        tokens.emplace_back("</s>");
        ctranslate2::TranslationOptions options;
        // Drafts are replaced as speech changes. Search more alternatives
        // for the completed phrase using the same loaded model.
        options.beam_size = final ? 4 : 1;
        options.max_decoding_length = std::min<size_t>(192, tokens.size() * 3 + 12);
        options.no_repeat_ngram_size = 4;
        auto results = model.translate_batch({tokens},options);
        return target.DecodePieces(results.at(0).hypotheses.at(0));
    }
};

// All calls are serialized on the translation queue. Touching a loaded
// engine keeps both legs of the current route at the front of the cache.
std::list<std::pair<std::string, std::unique_ptr<Engine>>> engines;

bool touchEngine(const char *dir) {
    auto it = std::find_if(engines.begin(), engines.end(), [dir](const auto &p) { return p.first == dir; });
    if (it == engines.end()) return false;
    engines.splice(engines.begin(), engines, it);
    return true;
}

Engine &cachedEngine(const char *dir) {
    if (!touchEngine(dir)) {
        if (engines.size() == 3) engines.pop_back();
        engines.emplace_front(dir, std::make_unique<Engine>(dir));
    }
    return *engines.front().second;
}
}

extern "C" bool gl_cached(const char *dir) noexcept {
    return touchEngine(dir);
}

extern "C" bool gl_prepare(const char *dir) noexcept {
    try {
        cachedEngine(dir);
        return true;
    } catch (...) {
        return false;
    }
}

extern "C" const char *gl_translate(const char *dir, const char *text, const char *prefix, bool final) noexcept {
    try {
        static std::string output;
        output = cachedEngine(dir).translate(text, prefix, final);
        return output.c_str();
    } catch (...) {
        return nullptr;
    }
}
