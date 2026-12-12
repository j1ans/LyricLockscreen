#ifndef LL_TIMELINE_H
#define LL_TIMELINE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Supply finite song times in seconds, sorted by nondecreasing start. */
typedef struct LLTimelineCue {
    double start;
    double end;
} LLTimelineCue;

typedef struct LLTimelineState {
    size_t index;    /* Centered row, or SIZE_MAX when there are no cues. */
    bool active;     /* Keep the row centered but dim it during a break. */
    double nextTime; /* Next change in song seconds, or INFINITY. */
} LLTimelineState;

/* The last cue at a shared start wins. Each call also works after a seek. */
LLTimelineState LLTimelineAt(const LLTimelineCue *cues, size_t count, double position);

/* Returns animation duration in wall seconds. Pauses and reverse seeks snap. */
double LLTimelineTransition(const LLTimelineCue *cues, size_t count, size_t index, double rate);

#ifdef __cplusplus
}
#endif

#endif
