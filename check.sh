#!/bin/bash
# Keep correctness reproducible across machines. Wall time is diagnostic.
set -euo pipefail
cd "$(dirname "$0")"
swift test
swift run -c release trace-bench | LC_ALL=C awk '
  BEGIN {
    frozen["FirstLight"] = "[1295, 1267, 1295, 599, 0, 294, 12, 599, 0, 8, 0, 0]"
    frozen["Wellington"] = "[497, 491, 497, 238, 0, 63, 5, 238, 0, 1, 0, 0]"
    frozen["Berlin"] = "[325, 324, 324, 138, 0, 34, 0, 138, 0, 0, 0, 0]"
  }
  { print }
  /^evidence / && $2 != "columns:" {
    site = $2
    vector = $0
    sub(/^evidence [^ ]+ /, "", vector)
    if (!(site in frozen) || vector != frozen[site]) {
      print "Unexpected evidence counters for " site ". Expected " frozen[site] > "/dev/stderr"
      exit 1
    }
    seen[site]++
  }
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
  END {
    for (site in frozen) {
      if (seen[site] != 1) {
        print "Expected one valid report for " site > "/dev/stderr"
        exit 1
      }
    }
    if (verified != 1) exit 1
  }
'
