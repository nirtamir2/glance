// C boundary for the two C++ libraries. Called only from the translation queue.
#include <ctranslate2/translator.h>
#include <sentencepiece_processor.h>
#include <string>
#include <memory>

namespace {
struct Engine {
    sentencepiece::SentencePieceProcessor source, target;
    ctranslate2::Translator model;
    explicit Engine(const std::string &directory)
        : model(directory, ctranslate2::Device::CPU, ctranslate2::ComputeType::INT8,
                {0}, false, ctranslate2::ReplicaPoolConfig{4}) {
        if (!source.Load(directory + "/source.spm").ok() || !target.Load(directory + "/target.spm").ok())
            throw std::runtime_error("Tokenizer unavailable");
    }
    std::string translate(const char *text) {
        auto tokens = source.EncodeAsPieces(text);
        tokens.emplace_back("</s>");
        ctranslate2::TranslationOptions options;
        options.beam_size = 4;
        options.max_decoding_length = std::min<size_t>(192, tokens.size() * 3 + 12);
        options.no_repeat_ngram_size = 4;
        auto results = model.translate_batch({tokens},options);
        return target.DecodePieces(results.at(0).hypotheses.at(0));
    }
};
}

extern "C" const char *gl_hebrew(const char *dir, const char *text) noexcept {
    try {
        static Engine engine(dir);
        static std::string output;
        output = engine.translate(text);
        return output.c_str();
    } catch (...) {
        return nullptr;
    }
}
