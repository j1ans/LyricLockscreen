#include "LLTimeline.h"
#include <math.h>

static size_t LLFirstStartAfter(const LLTimelineCue *cues, size_t count, double position) {
    size_t low = 0, high = count;
    while (low < high) {
        size_t mid = low + (high - low) / 2;
        if (cues[mid].start <= position) low = mid + 1;
        else high = mid;
    }
    return low;
}

LLTimelineState LLTimelineAt(const LLTimelineCue *cues, size_t count, double position) {
    if (!cues || !count) return (LLTimelineState){SIZE_MAX, false, INFINITY};

    size_t next = LLFirstStartAfter(cues, count, position);
    if (!next) return (LLTimelineState){0, false, cues[0].start};

    size_t current = next - 1;
    /* Bridge short breaths. A new start always takes priority over an old end. */
    double dimAt = cues[current].end + 0.35;
    bool active = position < dimAt;
    double nextTime = next < count ? cues[next].start : INFINITY;
    if (active && dimAt < nextTime) nextTime = dimAt;
    return (LLTimelineState){current, active, nextTime};
}

double LLTimelineTransition(const LLTimelineCue *cues, size_t count, size_t index, double rate) {
    if (!cues || index >= count || !isfinite(rate) || rate <= 0.0) return 0.0;
    const double normal = 0.48;
    size_t next = LLFirstStartAfter(cues, count, cues[index].start);
    if (next == count) return normal;
    /* Leave a quarter of the interval free before the following transition. */
    double interval = (cues[next].start - cues[index].start) / rate;
    return fmin(normal, 0.75 * interval);
}
