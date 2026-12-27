#!/bin/bash
# Keep correctness reproducible across machines. Wall time is diagnostic.
set -euo pipefail
cd "$(dirname "$0")"
swift test
swift run -c release trace-bench | LC_ALL=C awk '
  { print }
  /^results auto,/ {
    expected = "1295 [1264, 1267, 599, 0, 1295, 294, 481, 480, 12, 0, 393, 0]"
    counts = $0
    sub(/^.*autoWrong /, "", counts)
    sub(/\].*$/, "]", counts)
    if (counts != expected) {
      print "FirstLight counters changed. Expected " expected > "/dev/stderr"
      exit 1
    }
    verified++
    if (!index($0, " p95(ms) ") || $NF !~ /^[0-9]+([.][0-9]+)?([eE][-+]?[0-9]+)?$/) {
      print "warning: Search p95 unavailable." > "/dev/stderr"
    } else if ($NF + 0 > 1) {
      print "warning: Search p95 " $NF " ms exceeds the 1 ms reference." > "/dev/stderr"
    }
  }
  END { if (verified != 1) exit 1 }
'
