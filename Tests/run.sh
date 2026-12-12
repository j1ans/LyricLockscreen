#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
out="$(mktemp -d "${TMPDIR:-/tmp}/LLTests.XXXXXXXX")"
trap 'rm -f "$out/art" "$out/motion" "$out/layout" "$out/timeline" "$out/lyrics"; rmdir "$out"' EXIT
xcrun clang -std=c11 -Wall -Wextra -Werror -O2 LLTimeline.c Tests/LLTimelineTests.c -o "$out/timeline"
"$out/timeline"
for native in 0 1; do
    xcrun clang -fobjc-arc -fblocks -Wall -Werror -DLL_NATIVE_EXPERIMENT="$native" -I. -I"${TRANSLYRIC_DIR:-../TransLyric}" \
    -isystem "$(xcrun --sdk macosx --show-sdk-path)/usr/include/libxml2" \
    -framework Foundation -lxml2 LLAppleLyrics.m LLTranslation.m Tests/LLAppleLyricsTests.m -o "$out/lyrics"
    "$out/lyrics"
done
xcrun clang -fobjc-arc -fblocks -Wall -Werror -framework AppKit -framework CoreText LLLineLayout.m Tests/LLLineLayoutTests.m -o "$out/layout"
"$out/layout"
xcrun clang -std=c11 -Wall -Wextra -Werror -O2 LLTimeline.c LLMotion.c Tests/LLMotionTests.c -o "$out/motion"
"$out/motion"
xcrun clang -std=c11 -Wall -Wextra -Werror -O2 Tests/LLBackdropTests.c -o "$out/art"
"$out/art"
