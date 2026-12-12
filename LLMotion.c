#include "LLMotion.h"
#include <math.h>

double LLScrollStart(const LLTimelineCue *cues, size_t count, size_t index,
                     double rate, double settlingDuration) {
    if (!cues || index >= count) return INFINITY;
    double start = cues[index].start;
    if (!isfinite(rate) || rate <= 0 || !isfinite(settlingDuration) || settlingDuration <= 0)
        return start;

    while (index && cues[index - 1].start == start) --index;
    if (!index) return start;
    LLTimelineCue prev = cues[index - 1];
    double trigger = fmax(start - rate * settlingDuration, prev.end - 0.5);

    // Give a short line at least half its sung interval before moving again.
    // An overlapping voice cannot postpone movement past the new sung start.
    // Thus each trigger is in (previous start, start], even at adjacent doubles.
    double midpoint = prev.start + (fmin(prev.end, start) - prev.start) * 0.5;
    double earliest = fmax(midpoint, nextafter(prev.start, start));
    return fmin(start, fmax(earliest, trigger));
}

static size_t LLLastInGroup(const LLTimelineCue *cues, size_t count, size_t index) {
    while (index + 1 < count && cues[index + 1].start == cues[index].start) ++index;
    return index;
}

LLTimelineState LLScrollAt(const LLTimelineCue *cues, size_t count, double position,
                           double rate, const double *durations) {
    if (!cues || !count) return (LLTimelineState){SIZE_MAX, false, INFINITY};

    // Seek by raw starts. At most the immediately following group can already
    // be moving into place, regardless of its settling duration.
    size_t low = 0, high = count;
    while (low < high) {
        size_t mid = low + (high - low) / 2;
        if (cues[mid].start <= position) low = mid + 1;
        else high = mid;
    }
    size_t target = low ? low - 1 : LLLastInGroup(cues, count, 0);
    double nextTime = INFINITY;
    while (target + 1 < count) {
        size_t next = LLLastInGroup(cues, count, target + 1);
        double trigger = LLScrollStart(cues, count, next, rate, durations ? durations[next] : 0);
        if (!(trigger <= position)) {
            nextTime = trigger;
            break;
        }
        target = next;
    }
    return (LLTimelineState){target, cues[target].start <= position, nextTime};
}
