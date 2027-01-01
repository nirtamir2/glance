#include "voice.h"
#include "tinyasr.h"
#include <nlohmann/json.hpp>
#include <algorithm>
#include <chrono>
#include <condition_variable>
#include <deque>
#include <fstream>
#include <mutex>
#include <thread>

extern "C" bool gl_prepare(const char *) noexcept;
extern "C" const char *gl_translate(const char *, const char *, const char *, bool) noexcept;

namespace {
using namespace std::chrono;
enum Event { Ready = 1, Draft, Final, Translation, Done, Error, Drained };
struct Message { uint64_t code; std::string text; };
struct Job { uint64_t id; std::string text; bool final; };

// One foreground capture at a time. A token prevents a delayed permission
// callback or old audio buffer from feeding a later session.
struct Stream {
    std::mutex lock;
    std::condition_variable changed;
    std::deque<Message> events;
    std::deque<Job> jobs;
    std::deque<int16_t> pcm;
    uint64_t mic = 0;
    bool connected = false, stop = false, acknowledged = false, cancelled = false;
    void send(uint64_t code, std::string text = {}) {
        std::lock_guard<std::mutex> guard(lock);
        events.push_back({code, std::move(text)});
    }
    void recognize(const char *data, double &through) {
        if (!data) throw std::runtime_error("Speech recognition stopped.");
        for (const auto &e : nlohmann::json::parse(data)) {
            bool final = e.at("type") == "commit";
            if (!final && e.at("type") != "partial") continue;
            std::string line;
            double end = through;
            int count = 0;
            for (auto key : {"words", "open", "tail"}) {
                if ((final != (std::string(key) == "words")) || !e.contains(key)) continue;
                for (auto &word : e.at(key)) {
                    double a = word.value("start", 0.), b = word.value("end", 0.);
                    if (b > a && b <= end) continue;
                    if (!line.empty() && !word.value("join", false)) {
                        if (count >= 13 || (count >= 3 && a - end >= .38) ||
                            std::string(".?!").find(line.back()) != std::string::npos) {
                            line += '\n';
                            count = 0;
                        } else line += ' ';
                    }
                    line += word.at("text").get<std::string>();
                    ++count;
                    end = std::max(end, b);
                }
            }
            if (final) through = end;
            if (!line.empty()) send(final ? Final : Draft, std::move(line));
        }
    }
    void run(std::string dir, uint64_t mode, bool sample) {
        const bool he = mode == 2;
        const auto model = dir + (he ? "/he.tzf" : "/en-ru-uk.tzf");
        const auto opus = dir + "/opus";
        std::ifstream file;
        if (sample) {
            file.open(dir + (he ? "/he.pcm" : "/en.pcm"), std::ios::binary);
            if (!file) throw std::runtime_error("Sample unavailable.");
        }
        char err[512] = {};
        std::unique_ptr<tinyasr_models, decltype(&tinyasr_free)> models(
            tinyasr_load_file(model.c_str(), (dir + "/silero_vad.onnx").c_str(), err, sizeof err), tinyasr_free);
        if (!models) throw std::runtime_error("Could not open the speech model.");
        std::unique_ptr<tinyasr_session, decltype(&tinyasr_session_free)> asr(
            tinyasr_session_new(models.get(), he ? "he" : "en", nullptr, 4, 0, err, sizeof err), tinyasr_session_free);
        if (!asr) throw std::runtime_error("Could not start captions.");
        if (!mode && !gl_prepare(opus.c_str())) throw std::runtime_error("Translation model unavailable.");
        std::unique_lock<std::mutex> guard(lock);
        changed.wait(guard, [&] { return connected || stop || cancelled || sample; });
        if (stop || cancelled) return;
        events.push_back({Ready, {}});
        auto tick = steady_clock::now();
        double through = 0;
        bool finished = false;
        for (;;) {
            if (cancelled) return;
            if (!jobs.empty()) {
                Job j = std::move(jobs.front());
                jobs.pop_front();
                guard.unlock();
                const char *out = gl_translate(opus.c_str(), j.text.c_str(), "", j.final);
                if (out && *out) send(Translation + 16 * j.id, out);
                else if (j.final) send(Error, "Could not translate this phrase.");
                guard.lock();
            } else if (finished) {
                if (acknowledged) return;
                changed.wait(guard);
            } else if ((sample && stop) || (!sample && stop && pcm.empty())) {
                guard.unlock();
                recognize(tinyasr_session_finish(asr.get()), through);
                // Let Blood enqueue translations for the last committed words
                // before signalling Done, including when the UI is suspended.
                send(Drained);
                finished = true;
                guard.lock();
            } else if (sample && steady_clock::now() < tick) {
                changed.wait_until(guard, tick);
            } else if (!sample && pcm.empty()) {
                changed.wait(guard);
            } else {
                int16_t input[1600];
                size_t n;
                if (sample) {
                    file.read(reinterpret_cast<char *>(input), sizeof(input));
                    n = file.gcount() / sizeof(int16_t);
                    if (!n) { stop = true; continue; }
                    tick += milliseconds(100);
                } else {
                    n = std::min<size_t>(pcm.size(), 1600);
                    std::copy_n(pcm.begin(), n, input);
                    pcm.erase(pcm.begin(), pcm.begin() + n);
                }
                guard.unlock();
                float mono[1600];
                for (size_t i = 0; i < n; ++i) mono[i] = input[i] / 32768.f;
                recognize(tinyasr_session_push(asr.get(), mono, n), through);
                guard.lock();
            }
        }
    }
};
std::mutex state, inference;
std::shared_ptr<Stream> current;
std::string path;
uint64_t serial = 0;
std::shared_ptr<Stream> stream() {
    std::lock_guard<std::mutex> guard(state);
    return current;
}
thread_local std::string payload;
}

void mobile_configure(const char *dir) {
    std::lock_guard<std::mutex> guard(state);
    path = dir;
}
void gc_mobile_start(uint64_t mode, bool sample) {
    std::lock_guard<std::mutex> guard(state);
    if (current) {
        std::lock_guard<std::mutex> old(current->lock);
        current->cancelled = true;
        current->changed.notify_one();
    }
    auto s = current = std::make_shared<Stream>();
    if (!sample) s->mic = ++serial;
    std::thread([s, mode, sample, dir = path] {
        std::lock_guard<std::mutex> worker(inference);
        try { s->run(dir, mode, sample); }
        catch (const std::exception &e) { s->send(Error, e.what()); }
        std::lock_guard<std::mutex> guard(s->lock);
        s->mic = 0;
        s->events.push_back({Done, {}});
    }).detach();
}
uint64_t mobile_microphone() {
    auto s = stream();
    if (!s) return 0;
    std::lock_guard<std::mutex> guard(s->lock);
    return s->mic;
}
void mobile_connected(uint64_t token) {
    auto s = stream();
    if (!s) return;
    std::lock_guard<std::mutex> guard(s->lock);
    if (!token || token != s->mic) return;
    s->connected = true;
    s->changed.notify_one();
}
void mobile_samples(uint64_t token, const int16_t *pcm, size_t n) {
    auto s = stream();
    if (!s) return;
    std::lock_guard<std::mutex> guard(s->lock);
    if (!token || token != s->mic) return;
    s->pcm.insert(s->pcm.end(), pcm, pcm + n);
    if (s->pcm.size() > 16000 * 8) {
        s->events.push_back({Error, "Audio fell behind. Try captions only."});
        s->stop = true;
        s->mic = 0;
    }
    s->changed.notify_one();
}
void mobile_failed(uint64_t token, const char *message) {
    auto s = stream();
    if (!s) return;
    std::lock_guard<std::mutex> guard(s->lock);
    if (token && token != s->mic) return;
    if (message) s->events.push_back({Error, message});
    s->mic = 0;
    s->stop = true;
    s->changed.notify_one();
}
void gc_mobile_stop() { mobile_failed(0, nullptr); }
uint64_t gc_mobile_pop() {
    auto s = stream();
    if (!s) return 0;
    std::lock_guard<std::mutex> guard(s->lock);
    if (s->events.empty()) return 0;
    auto code = s->events.front().code;
    payload = std::move(s->events.front().text);
    s->events.pop_front();
    return code;
}
uint64_t gc_mobile_read(uint8_t *p, size_t cap) {
    size_t n = std::min(cap, payload.size());
    std::copy_n(payload.data(), n, p);
    payload.clear();
    return n;
}
void gc_mobile_translate(uint64_t id, const uint8_t *text, size_t n, bool final) {
    auto s = stream();
    std::lock_guard<std::mutex> guard(s->lock);
    while (!s->jobs.empty() && !s->jobs.back().final) s->jobs.pop_back();
    s->jobs.push_back({id, std::string(reinterpret_cast<const char *>(text), n), final});
    s->changed.notify_one();
}
void gc_mobile_drained() {
    auto s = stream();
    std::lock_guard<std::mutex> guard(s->lock);
    s->acknowledged = true;
    s->changed.notify_one();
}
