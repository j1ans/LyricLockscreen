#include "../LLTimeline.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>

#define COUNT(a) (sizeof(a) / sizeof((a)[0]))

static void expect(const LLTimelineCue *cues, size_t count, double at, size_t index,
                   bool active, double next) {
    LLTimelineState result = LLTimelineAt(cues, count, at);
    assert(result.index == index);
    assert(result.active == active);
    assert(result.nextTime == next || fabs(result.nextTime - next) < 1e-10);
    assert(isinf(result.nextTime) || result.nextTime > at);
}

static void testBoundariesAndSeeks(void) {
    const LLTimelineCue cues[] = {{2, 4}, {4.2, 6}, {10, 11}};
    const size_t n = COUNT(cues);
    expect(NULL, 0, 0, SIZE_MAX, false, INFINITY);
    expect(NULL, n, 0, SIZE_MAX, false, INFINITY);
    expect(cues, 0, 0, SIZE_MAX, false, INFINITY);
    expect(cues, n, -1, 0, false, 2);
    expect(cues, n, nextafter(2, 0), 0, false, 2);
    expect(cues, n, 2, 0, true, 4.2);
    expect(cues, n, 4.1, 0, true, 4.2);
    expect(cues, n, 4.2, 1, true, 6.35);
    expect(cues, n, 6.0 + 0.35, 1, false, 10);
    expect(cues, n, 9.8, 1, false, 10);
    expect(cues, n, 10, 2, true, 11.35);
    expect(cues, n, 20, 2, false, INFINITY);
    /* Seek backwards and hold a fixed position while paused. */
    for (int i = 0; i < 5; ++i) expect(cues, n, 3.25, 0, true, 4.2);
    expect(cues, n, 10.1, 2, true, 11.35);
    expect(cues, n, 0, 0, false, 2);
}

static void testOverlapsAndTies(void) {
    const LLTimelineCue cues[] = {{0, 7}, {1, 5}, {1, 2}, {4, 6}, {4, 8}};
    const size_t n = COUNT(cues);
    expect(cues, n, 0, 0, true, 1);
    expect(cues, n, 1, 2, true, 2.35);
    expect(cues, n, 3, 2, false, 4);
    expect(cues, n, 4, 4, true, 8.35);
    expect(cues, n, 9, 4, false, INFINITY);
    expect(cues + 1, 2, 0.9, 0, false, 1);
    expect(cues + 1, 2, 1, 1, true, 2.35);
}

static void testTransition(void) {
    const LLTimelineCue cues[] = {{0, 2}, {3, 3.1}, {3, 3.2}, {3.25, 4}};
    const size_t n = COUNT(cues);
    double normal = LLTimelineTransition(cues, n, 0, 1);
    assert(normal >= 0.42 && normal <= 0.55);
    assert(LLTimelineTransition(cues, n, 3, 1) == normal);
    assert(LLTimelineTransition(cues, n, 2, 0) == 0);
    assert(LLTimelineTransition(cues, n, 2, -1) == 0);
    assert(LLTimelineTransition(cues, n, 2, NAN) == 0);
    assert(LLTimelineTransition(cues, n, 2, INFINITY) == 0);
    assert(LLTimelineTransition(cues, n, SIZE_MAX, 1) == 0);
    assert(LLTimelineTransition(NULL, 0, 0, 1) == 0);
    for (double rate = 0.25; rate <= 4; rate *= 2) {
        double duration = LLTimelineTransition(cues, n, 2, rate);
        assert(duration > 0 && duration < 0.25 / rate);
        assert(duration <= normal);
        assert(duration == LLTimelineTransition(cues, n, 1, rate));
    }
}

int main(void) {
    testBoundariesAndSeeks();
    testOverlapsAndTies();
    testTransition();
    puts("LLTimeline tests passed");
    return 0;
}
