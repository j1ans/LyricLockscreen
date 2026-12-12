#include "../LLMotion.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>

#define COUNT(a) (sizeof(a) / sizeof((a)[0]))

static void expect(const LLTimelineCue *cues, size_t count, const double *durations,
                   double rate, double at, size_t index, bool started, double next) {
    LLTimelineState result = LLScrollAt(cues, count, at, rate, durations);
    assert(result.index == index);
    assert(result.active == started);
    assert(result.nextTime == next || fabs(result.nextTime - next) < 1e-10);
    assert(isinf(result.nextTime) || result.nextTime > at);
}

static void testAnticipationAndSeeks(void) {
    const LLTimelineCue cues[] = {{2, 4.5}, {5, 7.25}, {7.5, 9}, {18, 19}};
    const double durations[] = {0, 0.75, 1.25, 0.5};
    const size_t n = COUNT(cues);
    assert(LLScrollStart(cues, n, 0, 1, 1) == 2);
    // First move is limited by settling time, second by the previous tail.
    expect(cues, n, durations, 1, -1, 0, false, 4.25);
    expect(cues, n, durations, 1, 2, 0, true, 4.25);
    expect(cues, n, durations, 1, nextafter(4.25, 0), 0, true, 4.25);
    expect(cues, n, durations, 1, 4.25, 1, false, 6.75);
    expect(cues, n, durations, 1, 5, 1, true, 6.75);
    expect(cues, n, durations, 1, 6.75, 2, false, 17.5);
    expect(cues, n, durations, 1, 15, 2, true, 17.5);
    expect(cues, n, durations, 1, 17.5, 3, false, INFINITY);
    expect(cues, n, durations, 1, 30, 3, true, INFINITY);
    // Seek back to the middle of an approach, then before the song.
    expect(cues, n, durations, 1, 4.375, 1, false, 6.75);
    expect(cues, n, durations, 1, 0, 0, false, 4.25);
    expect(cues, 1, durations, 1, 0, 0, false, INFINITY);
}

static void testRatesAndFallbacks(void) {
    const LLTimelineCue cues[] = {{1, 4.5}, {5, 6}};
    const double durations[] = {0, 0.75};
    const size_t n = COUNT(cues);
    expect(cues, n, durations, 0.5, 4.25, 0, true, 4.625);
    expect(cues, n, durations, 2, 3.5, 0, true, 4);
    expect(cues, n, durations, 2, 4, 1, false, INFINITY);
    expect(cues, n, NULL, 1, 4.875, 0, true, 5);
    const double invalid[] = {0, -1, INFINITY, NAN};
    for (size_t i = 0; i < COUNT(invalid); ++i) {
        expect(cues, n, durations, invalid[i], 4.875, 0, true, 5);
        assert(LLScrollStart(cues, n, 1, 1, invalid[i]) == 5);
    }
    expect(NULL, n, NULL, 1, 0, SIZE_MAX, false, INFINITY);
    expect(cues, 0, NULL, 1, 0, SIZE_MAX, false, INFINITY);
    assert(isinf(LLScrollStart(NULL, n, 0, 1, 1)));
    assert(isinf(LLScrollStart(cues, n, n, 1, 1)));
}

static void testDuetsAndOverlaps(void) {
    const LLTimelineCue cues[] = {{1, 2}, {1, 9}, {3, 8}, {3, 4}, {5, 6.25}, {6, 7}};
    const double durations[] = {0, 0, 0, 2, 1, 1};
    const size_t n = COUNT(cues);
    // Last singer in each group is the sole scroll target. The long opening
    // note must not delay the second group beyond its actual start at 3.
    expect(cues, n, durations, 1, 0, 1, false, 3);
    expect(cues, n, durations, 1, 2.75, 1, true, 3);
    expect(cues, n, durations, 1, 3, 3, true, 4);
    expect(cues, n, durations, 1, 4, 4, false, 5.75);
    expect(cues, n, durations, 1, 5.75, 5, false, INFINITY);
    // These two rows should move together, using the winning row's duration.
    const LLTimelineCue simultaneous[] = {{0, 1}, {3, 4}, {3, 5}};
    const double leads[] = {0, 0.25, 1};
    expect(simultaneous, 3, leads, 1, 1.5, 0, true, 2);
    expect(simultaneous, 3, leads, 1, 2, 2, false, INFINITY);
    assert(LLScrollStart(simultaneous, 3, 1, 1, 1) == LLScrollStart(simultaneous, 3, 2, 1, 1));
}

static void testFastLines(void) {
    double adjacent = nextafter(1, 2);
    const LLTimelineCue cues[] = {{1, adjacent}, {adjacent, 1.25}, {1.25, 1.3},
                                  {1.375, 1.375}, {1.5, 7}, {1.501, 2}, {1.502, 2}};
    const double durations[] = {0.1, 3, 0.01, 1, 9, 0.1, 2};
    const size_t n = COUNT(cues);
    assert(LLScrollStart(cues, n, 1, 1, 3) == adjacent);
    for (double rate = 0.25; rate <= 4; rate *= 2) {
        for (size_t i = 1; i < n; ++i) {
            double start = LLScrollStart(cues, n, i, rate, durations[i]);
            assert(start > cues[i - 1].start && start <= cues[i].start);
            double before = nextafter(start, -INFINITY);
            expect(cues, n, durations, rate, before, i - 1, true, start);
            double next = i + 1 < n ? LLScrollStart(cues, n, i + 1, rate, durations[i + 1]) : INFINITY;
            expect(cues, n, durations, rate, start, i, start == cues[i].start, next);
            expect(cues, n, durations, rate, cues[i].start, i, true, next);
        }
    }
}

int main(void) {
    testAnticipationAndSeeks();
    testRatesAndFallbacks();
    testDuetsAndOverlaps();
    testFastLines();
    puts("LLMotion tests passed");
    return 0;
}
