#ifndef LL_MOTION_H
#define LL_MOTION_H

#include "LLTimeline.h"

#ifdef __cplusplus
extern "C" {
#endif

/*
 * Song time to start moving toward index, or INFINITY for an invalid index.
 * As in LLTimelineAt, cues are sorted and the last row at a shared start wins.
 * settlingDuration is in wall seconds; the half-second tail is in song time.
 * A pause, reverse playback or unusable duration disables anticipation.
 * The first group is already centered in the intro and returns its own start.
 */
double LLScrollStart(const LLTimelineCue *cues, size_t count, size_t index,
                     double rate, double settlingDuration);

/*
 * durations holds one settling duration per row, or NULL for no anticipation.
 * index is the target row, including during its approach. active means only
 * that the target's sung start has arrived. nextTime is the next scroll start
 * in song time, never a highlight/dimming boundary. Use LLTimelineAt separately
 * for the singer and the next highlight event.
 */
LLTimelineState LLScrollAt(const LLTimelineCue *cues, size_t count, double position,
                           double rate, const double *durations);

#ifdef __cplusplus
}
#endif

#endif
