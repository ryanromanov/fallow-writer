#!/bin/sh
# Runs the iPhone and iPad interface's tests (Tests/FallowTouchTests) on an iOS simulator.
# They're iOS-only, so `swift test` on the Mac builds them empty. Pass a simulator's name to
# use another than the default, such as "iPad Pro 13-inch (M5)".
set -u
cd "$(dirname "$0")/.."
if [ $# -gt 0 ]; then
    destination="platform=iOS Simulator,name=$1"
else
    # The newest iPhone Pro this Xcode has, here or on CI, whose simulators differ.
    id="$(xcrun simctl list devices available | grep -E '^ +iPhone [0-9]+ Pro \(' | tail -1 | grep -oE '[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}')"
    destination="platform=iOS Simulator,id=$id"
fi
log="$(mktemp)"
trap 'rm -f "$log"' EXIT

# The result bundle goes to a fixed path, so CI can keep it when a run fails (xcodebuild
# refuses to overwrite one).
result=.build/ios-tests.xcresult
rm -rf "$result"
status=0
xcodebuild test -scheme FallowTouch -destination "$destination" \
    -derivedDataPath .build/xcode -resultBundlePath "$result" > "$log" 2>&1 || status=$?
# Shows the tests' own output, errors and the result, not the build's chatter.
grep -E '^[◇✔✘↳]|error:|\*\* TEST' "$log"
if [ "$status" -ne 0 ]; then
    # A failure with every test passing, or a test host that died, says why only outside the
    # lines above: crashes, restarts after a timeout, failing tests, the end of the log.
    echo "--- xcodebuild exited $status; what it said about why ---"
    grep -iE 'crash|unexpected exit|restarting|timed out|timeout|Failing tests|Testing failed|Test session results|\.xcresult|signal|Fatal error' "$log" | head -40
    echo "--- end of the log ---"
    tail -40 "$log"
fi
exit "$status"
