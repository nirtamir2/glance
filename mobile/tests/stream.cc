// Runs the production engines on a simulator using a synthetic microphone.
#include "../voice.h"
#include <cassert>
#include <chrono>
#include <cstdio>
#include <fstream>
#include <string>
#include <thread>
#include <vector>
using namespace std::chrono;

static std::string text() {
    uint8_t buffer[32768];
    auto n = gc_mobile_read(buffer, sizeof buffer);
    return {reinterpret_cast<char *>(buffer), n};
}

static uint64_t next() {
    auto deadline = steady_clock::now() + seconds(45);
    while (steady_clock::now() < deadline) {
        auto event = gc_mobile_pop();
        if (event) return event;
        std::this_thread::sleep_for(milliseconds(5));
    }
    assert(false && "Timed out waiting for the speech worker");
}

static void stream(const std::string &file, uint64_t mode, uint64_t oldToken) {
    std::ifstream input(file, std::ios::binary);
    assert(input);
    gc_mobile_start(mode, false);
    auto mic = mobile_microphone();
    assert(mic && mic != oldToken);
    mobile_failed(oldToken, "Late callback");
    mobile_connected(mic);
    assert(next() == 1);
    int16_t pcm[1600];
    int blocks = 0;
    // Five seconds fit in the bounded capture queue even on a slow simulator.
    while (blocks++ < 50 && input.read(reinterpret_cast<char *>(pcm), sizeof pcm))
        mobile_samples(mic, pcm, 1600);
    gc_mobile_stop();
    assert(!mobile_microphone());
    bool draft = false, drained = false, translated = false;
    std::string transcript;
    for (;;) {
        auto event = next();
        if (event == 5) break;
        auto line = text();
        if (event == 2) draft = true;
        if (event == 3) {
            transcript += line;
            if (mode == 0)
                gc_mobile_translate(42, reinterpret_cast<const uint8_t *>(line.data()), line.size(), true);
        }
        if (event == 7) {
            gc_mobile_drained();
            drained = true;
        }
        if (event == 42 * 16 + 4) translated |= line.find("רכבת") != std::string::npos;
        if (event == 6) fprintf(stderr, "Engine error: %s\n", line.c_str());
        assert(event != 6);
    }
    assert(drained && draft);
    assert(transcript.find(mode == 2 ? "רכבת" : "train") != std::string::npos);
    assert(translated == (mode == 0));
    printf("mode %llu passed\n", static_cast<unsigned long long>(mode));
}

int main(int argc, char **argv) {
    assert(argc == 2);
    std::string root = argv[1];
    mobile_configure(argv[1]);
    gc_mobile_start(1, false);
    auto token = mobile_microphone();
    mobile_failed(token, "Permission denied");
    assert(next() == 6 && text() == "Permission denied");
    assert(next() == 5);
    gc_mobile_start(0, false);
    gc_mobile_stop();
    assert(next() == 5 && !mobile_microphone());
    stream(root + "/en.pcm", 0, token);
    stream(root + "/he.pcm", 2, token);
    stream(root + "/en.pcm", 1, token);
    puts("Permission denial, cancellation, stale input, partials, finals and translation passed.");
}
