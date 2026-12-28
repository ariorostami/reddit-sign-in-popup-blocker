#!/bin/bash
# Opens a fixture page in the simulator's Safari and checks the result the page reports.
# Usage: check.sh <simulator-udid> <page> <expected result>
set -u
before=$(grep -c "^RESULT $2 " server.log)
xcrun simctl openurl "$1" "https://www.reddit.com/$2?$RANDOM" || { sleep 10; xcrun simctl openurl "$1" "https://www.reddit.com/$2?$RANDOM"; }
for _ in $(seq 60); do
  [ "$(grep -c "^RESULT $2 " server.log)" -gt "$before" ] && break
  sleep 1
done
actual=$(grep "^RESULT $2 " server.log | tail -n +$((before + 1)) | tail -1)
xcrun simctl io "$1" screenshot "/tmp/safari-shots/$2-${3// /-}.png" >/dev/null 2>&1
echo "expected: $2 popup $3 | got: ${actual:-nothing} | extension loaded: $(grep "^LOADED" server.log | tail -1 | cut -d" " -f2)"
[ "$actual" = "RESULT $2 popup $3" ]
