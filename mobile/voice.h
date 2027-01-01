#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
void mobile_configure(const char *path);
uint64_t mobile_microphone(void);
void mobile_connected(uint64_t token);
void mobile_failed(uint64_t token, const char *message);
void mobile_samples(uint64_t token, const int16_t *pcm, size_t n);
void gc_mobile_start(uint64_t mode, bool sample);
void gc_mobile_stop(void);
uint64_t gc_mobile_pop(void);
uint64_t gc_mobile_read(uint8_t *buffer, size_t capacity);
void gc_mobile_translate(uint64_t id, const uint8_t *text, size_t n, bool complete);
void gc_mobile_drained(void);
#ifdef __cplusplus
}
#endif
