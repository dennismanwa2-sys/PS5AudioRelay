#ifndef RELAY_PCM_H
#define RELAY_PCM_H
#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>
/* Callers serialize access. Capacity is fixed; callback performs no allocation. */
typedef struct {
 int16_t *samples;
 size_t read, count, target, channels, rate;
 bool buffering, adaptive;
 uint64_t underruns, dropped, received;
} RelayPCM;
void relay_pcm_init(RelayPCM *p, size_t channels, size_t rate, unsigned ms, bool adaptive);
void relay_pcm_target(RelayPCM *p, unsigned ms, bool adaptive);
void relay_pcm_fini(RelayPCM *p);
void relay_pcm_push(RelayPCM *p, const int16_t *samples, size_t count);
bool relay_pcm_pull(RelayPCM *p, int16_t *output, size_t count);
#endif
