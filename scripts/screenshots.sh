#!/bin/zsh
# Makes the App Store pictures in dist/screenshots from the invented sample trips, never from a
# real photo library. Run ./build.sh first. Each window comes to the front for a few seconds.
set -euo pipefail
cd "${0:A:h}/.."
app=$PWD/AOK-DaysThere.app
out=dist/screenshots
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p $out
swiftc scripts/window.swift -o $work/window & swiftc scripts/caption.swift -o $work/caption; wait

shoot() {   # shoot <file> <caption> <window title> <"bottom" or ""> <app options…>
  local file=$1 caption=$2 title=$3 scroll=$4; shift 4
  open -n $app --args --demo --clean --light "$@"
  sleep 3
  local pid=$(pgrep -f "$app/Contents/MacOS/AOK-DaysThere --demo")
  local id=$($work/window $pid "$title" 1320 840 $scroll) || { kill $pid; print -u2 "No window for $file"; exit 1; }
  screencapture -x -o -l$id $work/window.png
  kill $pid
  $work/caption $work/window.png "$caption" $out/$file.png
  print $out/$file.png
}
main=AOK-DaysThere
shoot 1-countries "Count your days in every country" $main ""
shoot 2-calendar  "See the whole year at a glance" $main bottom
shoot 3-schengen  "Keep track of the Schengen 90 days" $main "" --schengen
shoot 4-day       "Check any day, and correct it" $main "" --day
shoot 5-photos    "Browse your photos by place and day" $main "" --photos --country=PT
shoot 6-nearby    "Find every photo taken at one spot" "Photos Taken Here" "" --nearby
