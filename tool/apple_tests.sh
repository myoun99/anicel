#!/bin/bash
# What a head is asked on a Mac before a round is built from it: the steps of
# apple-engine-tests.yml, one place for GitHub's Mac and for the user's.
#
#   /bin/bash tool/apple_tests.sh <step>        one step, as the workflow asks it
#   /bin/bash tool/apple_tests.sh all [<card>]  every step, on a Mac of ours; with
#                                               a card, told on the board
#   /bin/bash tool/apple_tests.sh steps         their names, in their order
#
# 🗣️유저 2026-12-29 「맥은 그냥 맥북에서 빌드하면 되는거아닌가 … 깃 맥
# 6개제한때문에 기다리는거라던가 그런거 해결안되나」 (card the-rounds-apple-
# tests-run-on-the-users-mac): 75 to 95 minutes on GitHub's, about 18 on the
# user's. ⛔Not a runner: a public repository's pull requests would run on the
# user's machine. A session there runs this, on a commit it was asked about.
#
# WHAT A GREEN IS OF: the files, by their tree. `all` tells the board itself —
# begun, then the answer: green, red or unmeasured — and tool/apple_answer.dart
# reads it for the round. ⛔Nobody writes that line by hand. It is unmeasured,
# and no answer, where the checkout was not that commit's from the first step
# to the last.
#
# Exit codes: 0 green · 1 red · 2 unmeasured.
# ⚠️The Mac's own bash, 3.2. No `set -u`: it calls an empty "$@" unbound.
cd "$(dirname "$0")/.." || exit 2
ROOT=$PWD

STEPS="mac ipad names oldest pen engine"
MAC_APP=build/macos/Build/Products/Debug/Anicel.app
IPAD_APP=build/ios/iphoneos/Runner.app

says() {
  echo "$1 $2"
  [ -z "$GITHUB_STEP_SUMMARY" ] || echo "- $1 $2" >> "$GITHUB_STEP_SUMMARY"
}

# DEBUG, because what is asked is whether the Swift compiles, and a release
# build goes through tool/release_build.sh alone
# (every_release_build_is_stamped_one_way_test). Nothing in macos/Runner reads
# the configuration (#if DEBUG); a debug build compiles for this Mac's own CPU
# only, where the release is universal. Signed "-" (the project's own ad-hoc
# identity), with no certificate.
step_mac() { flutter build macos --debug; }

# The other app's Swift (관제 2026-12-27): with apple.yml turned off it was
# first compiled by TestFlight's build — the round's last, with everything
# else cut. For a device, as that build is.
step_ipad() { flutter build ios --debug --no-codesign; }

# The two apps just built are the ones a cable puts beside the user's own, and
# are named so; and what a Mac's session runs first goes on the Mac's own bash,
# 3.2 (관제 2026-12-28, card a-mac-comes-home-and-the-ipad-is-wired-to-it).
# Each answer is a line, which says which one it was.
step_names() {
  local failed=0 said code last script
  named() {
    local got
    got="$(plutil -extract "$2" raw "$1")" || got=
    if [ "$got" = "$3" ]; then says ✅ "$2: $got ($1)"
    else says ❌ "$2: [$got], not [$3] ($1)"; failed=1; fi
  }
  named $IPAD_APP/Info.plist CFBundleIdentifier com.myoun.anicel.qa
  named $IPAD_APP/Info.plist CFBundleDisplayName 'Anicel QA'
  named $MAC_APP/Contents/Info.plist CFBundleIdentifier com.myoun.anicel.qa
  named $MAC_APP/Contents/Info.plist CFBundleName 'Anicel QA'
  for script in tool/mac_ready_test.sh tool/to_device_test.sh; do
    if /bin/bash $script; then says ✅ $script; else says ❌ $script; failed=1; fi
  done
  # A runner lacks much of what it asks for (1): what is judged is that it
  # asked to the end.
  said="$(/bin/bash tool/mac_ready.sh 2>&1)" && code=0 || code=$?
  echo "$said"
  last="$(printf '%s\n' "$said" | tail -1)"
  case "$code $last" in
  "0 다 갖췄다." | "1 남은 것 "*) says ✅ "tool/mac_ready.sh: $last" ;;
  *) says ❌ "tool/mac_ready.sh: exit $code — $last"; failed=1 ;;
  esac
  return $failed
}

# The same two apps, asked whether they open on the oldest macOS and iOS they
# say they run on (관제 2026-12-29, card the-mac-app-says-macos-12-and-three-
# of-its-libraries-say-13): no Mac here is old enough to try it. What each
# binds is the crates' and the Swift's, the same in a debug build as in the
# one that goes out.
step_oldest() {
  /bin/bash tool/apple_opens_on_its_oldest_test.sh \
    && /bin/bash tool/apple_opens_on_its_oldest.sh $MAC_APP $IPAD_APP
}

# The pen's own tests, which ask AppKit what a Mac pen's lines rest on
# (native/pen/src/tests/appkit.rs). gpu-engine.yml's Mac job has them too, and
# was last dispatched five days before they were written, so no Mac had run
# them (관제 2026-12-25, card a-mac-pens-lines-come-out-jagged).
# ⚠️points_through_a_busy_app is GitHub's alone: it presses the machine's own
# mouse on a window that has to stand in front, and macOS 27 kept that window
# back on the user's Mac (검증/맥 2026-12-29). `all` says it was left out.
step_pen() {
  local only=
  [ -n "$GITHUB_ACTIONS" ] || only=--lib
  (cd packages/gpu_engine/rust \
    && bash "$ROOT/tool/cargo_turn.sh" test --locked --no-fail-fast -p pen $only)
}

step_engine() {
  mkdir -p build
  bash tool/engine_tests.sh build/engine-tests.txt
}

# Whether the checkout holds the commit's files and nothing else — but what a
# build's own pods write into the two app projects, which no step after the
# builds reads as theirs.
changed_beside_the_pods() {
  git status --porcelain | grep -v -e '^ M ios/' -e '^ M macos/' -e '^?? ios/' -e '^?? macos/'
}

# One line on the card, by the board's own tool. A note is what this file
# writes: marks, names and numbers, with nothing in it JSON would escape.
tell() {
  echo "$1"
  [ -n "$CARD" ] || return 0
  mkdir -p build
  printf '{"id":"%s","from":"검증/맥","to":"관제","note":"%s"}\n' "$CARD" "$1" > build/apple-tests-told.jsonl
  bash tool/run.sh board_say "$ANICEL_BOARD" build/apple-tests-told.jsonl \
    || echo "apple_tests: ⚠️the board was not told" >&2
}
plain() { tr '\n' ' ' | tr -cd 'A-Za-z0-9 ._()-' | tr -s ' '; }

all() {
  local commit tree head step mark from took answer=green passed=0 count=0 files said=
  CARD=$1
  commit="$(git rev-parse HEAD)" && tree="$(git rev-parse 'HEAD^{tree}')" || return 2
  head="tree=$tree commit=$commit"
  unmeasured() { tell "apple-tests unmeasured $head — $1"; }
  [ "$(uname)" = Darwin ] || { unmeasured "not a Mac"; return 2; }
  [ -z "$(git status --porcelain)" ] || { unmeasured "the checkout holds more than the commit"; return 2; }
  # A Mac that sleeps in the middle stands the clock the round waits by.
  caffeinate -ims -w $$ &
  tell "apple-tests begun $head"
  flutter pub get --offline || { unmeasured "a package is not on this Mac"; return 2; }
  mkdir -p build/apple-tests
  for step in $STEPS; do
    from=$(date +%s)
    if "step_$step" > "build/apple-tests/$step.log" 2>&1; then mark=✅; passed=$((passed + 1))
    else mark=❌; answer=red; fi
    took=$(($(date +%s) - from))
    count=$((count + 1))
    echo "$mark $step ${took}s — build/apple-tests/$step.log"
    said="$said · $mark $step ${took}s"
  done
  [ "$(git rev-parse HEAD)" = "$commit" ] || { unmeasured "the checkout moved to another commit meanwhile"; return 2; }
  [ -z "$(changed_beside_the_pods)" ] || { unmeasured "files were changed meanwhile"; return 2; }
  files=$(wc -l < build/engine-tests.txt | tr -d ' ')
  tell "apple-tests $answer $head steps=$passed/$count files=$files$said · left out: points_through_a_busy_app · $(xcodebuild -version | plain) · macOS $(sw_vers -productVersion | plain) · $( (cd packages/gpu_engine/rust && rustc --version) | plain)"
  [ $answer = green ]
}

case "$1" in
all) shift; all "$@" ;;
steps) echo "$STEPS" ;;
*)
  case " $STEPS " in
  *" $1 "*) [ -n "$1" ] && "step_$1" ;;
  *) echo "usage: apple_tests.sh all [<card>] | steps | $(echo "$STEPS" | tr ' ' '|')" >&2; exit 2 ;;
  esac
  ;;
esac
