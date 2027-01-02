#!/usr/bin/env bash
# What a lane's gate, its stamp, its send and its land DO — run by hand; the
# suite spawns no process (tests_do_not_race_the_code_test), so what holds
# each step in its place there is the order of its lines
# (test/tool/a_land_takes_only_what_its_gates_measured_test.dart,
# a_lane_made_on_one_machine_lands_on_another_test.dart).
#
# 🚨IT RUNS IN SCRATCH REPOSITORIES, never in this one: a bare "mirror", a
# "home" clone that holds the trunk and an "away" clone that named itself,
# each given a copy of the lane script beside this file. `flutter` and
# `dart` are stand-ins first on PATH that write down every call — so 「the
# gates ran」 and 「the gates did not run」 are COUNTED, not believed — and
# can be told to be slow, to fail, or to edit or commit in the lane while a
# gate runs.
#
# What it holds (2026-10-08, card a-sent-lane-is-gated-once): a gate stamps
# the commit it passed on and nothing else · a lane that moved under its
# gates is neither stamped nor merged · a sent lane carries its stamp, and
# only the stamp of the very commit sent · a lane gated on its commit, on a
# trunk that has not moved, lands without being measured again — and every
# other lane is rebased and measured once · a stamp goes with its lane ·
# two lands started together both land, the second after the first · a
# lane that landed is kept on the machine that sent it while its worktree
# holds work nobody committed (card
# a-landed-lane-is-dropped-with-its-uncommitted-work).
#
# ⚠️The script before these changes fails 38 of the 70: it has no gate,
# refuses a sent lane that is behind the trunk, measures every lane twice,
# loses one of two lands started together, and deletes the uncommitted
# file.
#
# 🆕And the room (same day, same card — sections O to Q, 86 checks in
# all): the gates ask the machine before they launch — a gate for one of
# the four places, a land for the headroom alone — wait while there is no
# room, launch nothing when it cannot be measured, and run at Idle. ⚠️The
# script before THAT fails 12 of the 86: it asks nothing, so it neither
# waits nor refuses, and its gates run in the class it was started in.
# ⚠️It takes minutes, not seconds: the scratch lanes are real worktrees,
# and one section waits out the script's own twenty seconds.
#
# 🆕And the copy (2026-10-08, card the-mirror-login-lapsed — section R, 99
# checks in all): a backup that cannot reach the mirror says so, calls
# nothing mirrored and fails, on either machine; a land whose copy fails has
# still landed. ⚠️The script before THAT fails 4 of the 13 there: it ended
# on 「mirrored …」 and on 0 with both pushes failed.
#
# 🆕And together (2026-10-18, tests-crowd-the-machine-Q2 — section S): the
# architecture tests start while analyze still runs, and a red gate is shown
# from the output it left, not run a second time to print it.
#
# 🆕And refusal 8 (2026-11-05, gpu-engine-skeleton — section T, 117 checks
# in all): a lane pays for the crate it changed itself, not for crate
# commits the trunk took after it was opened; and a lane stamped on another
# machine still runs the crate's tests on this one before it merges.
# ⚠️The script before THAT fails 4 of the 11 there: it refuses the Dart
# lane, and lands a ledger row this machine's GPU never ran. ↩️From
# native-to-rust (2026-11-06) till the C went (2026-11-13) it also held
# that a crate lane was refused, before any crate test, when its engine —
# the native crates' answer key — was not built from its C; and that a
# lane that changed only the C ran the crates' tests too, held to it. And
# a run that passed no test is refused, though it exits 0.
#
# 🆕And the mirror's login (2026-11-05, gpu-engine-skeleton — section U,
# 119 checks in all): a `git` in front of the real one writes down every
# call of the whole run that reached the mirror, and none of them could ask
# for a login. ⚠️The script before THAT fails 1 of the 2 there: its backup
# pushed master, and its sync fetched it, free to ask.
#
# 🆕And offline (2026-11-06, native-memory-safety — section T's last case
# and section V, 135 checks in all): a crate lane whose lock names a crate
# this machine has not downloaded is refused, naming that crate and the
# command that would download it, and no gate of the whole run downloaded
# one. ⚠️The script before THAT fails 5 of the 7 there: it downloads the
# crate, and lands.
# ↩️And the turn every cargo takes (tool/cargo_turn.sh) is copied into the
# scratch trunk: since the gates took it (948f1c65d) every crate run here
# was red for want of it, the script under test and the one before alike.
# 🆕And pub the same (section V, 149 checks in all): a lane resolves
# offline, its gates run with --no-pub, and a package its locks name that
# this machine has not downloaded refuses the land — and the open, as no
# refusal of the gates'. A `flutter` that writes down every call that could
# download finds none in the whole run. ⚠️The script before THAT fails 10 of
# the 15 there: it resolves online, and lands.
# 🆕And this platform's crates (2026-11-07, native-memory-safety — section
# T's last case, 151 checks in all): of the crates not downloaded, refusal 8
# names those this machine's build takes — for its cfg, for its triple,
# through a member's manifest and through a crate's index entry — and none
# for another platform, and offers to fetch this platform's alone; the
# list is the real tool's (crates_for_host.dart), behind the stand-in
# `dart`. ⚠️The script before THAT fails 5 of the 8 there: it names every
# platform's, and offers to fetch them all.
# 🆕And one red hides nothing (same day, gpu-engine-skeleton — section T,
# 153 checks in all): the crates' tests run past a red crate, release runs
# after a red debug (↩️in `crate` alone since 2026-12-03, below), and the
# refusal names both. ⚠️The script before THAT
# fails both: it stops at debug's red.
# 🆕And where it looked (same day — sections T and V, 155 checks in all): a
# refusal to download names the cargo home or the pub cache it read. ⚠️The
# script before THAT fails both: it names what is missing, not from where.
# 🆕And a link (2026-11-08, the-hook-folder-lost-an-android-dep-file —
# section X, 171 checks in all): a lane holding a link to a folder outside
# it is dropped and landed with the folder's files kept. ⚠️The script
# before THAT fails 2 of the 5 there: on Windows its `git worktree remove`
# empties the folder through the junction.
# 🆕And the turn's signs of life (2026-11-12, a-long-land-loses-its-turn-at-
# 45-minutes — section Y, 180 checks in all): a turn two hours old whose land
# moved on lately is not taken over (↩️「beat lately」 — a test run under a
# land wrote a beat inside its turn, till the native gate went, 2026-11-13),
# one with no sign for 45 minutes is, a land
# whose turn was taken stops at its next step and lands nothing, and the turn
# it lost stays with the land that took it. ⚠️The script before THAT fails 6
# of the 9 there: it takes the beating land's turn, runs on beside the land
# that took its own and lands, and its exit removes the other land's turn.
# ↩️And a lane with no C (2026-11-13, what-still-runs-on-the-cpu — section
# T, 189 checks in all, for the one land that needed them): a lane that
# left no C behind landed with no engine asked for, none built and no
# parity run, while a lane that still held its C had its engine built from
# it and its parity run against it. That lane deleted the C, and took
# refusals 5 and 6 out of the script with the checks on them — the engine
# a crate lane was refused for, the C a lane changed, the engine behind
# its C, the lane with none: 175 checks in all.
# 🆕And first come, first served (2026-11-14, a-land-takes-its-turn-before-
# one-that-waited — section Z, 182 checks in all): a land that comes the
# moment the turn is free waits behind one that was waiting and lands after
# it, and a killed waiter's ticket holds no one back and goes. ⚠️The script
# before THAT fails 3 of the 7 there: the one that came later takes the
# turn at once and lands first, and the dead ticket stays.
# 🆕And not twice (2026-11-14, a-land-runs-the-crate-tests-the-lane-already-
# passed-here — section T, 199 checks in all): a profile green here with the
# same input is not run again, by `crate` or by the land after it; a red is
# asked again, alone, and what it said is kept; a line of Rust, a file the
# tests read from outside the crate, or a run of an edit nobody committed
# asks again; and a lane that changed only such a file pays refusal 8. The
# machine's folder is the run's own (LOCALAPPDATA), or a green kept by the
# last run would answer for this one's same bytes. ⚠️The script before THAT
# fails 9 of the 17 there: it runs the same input again, debug and release,
# builds the module for it, keeps no red, and lands the Dart file the
# crate's tests read with none of them run.
# 🆕And a land stops at its first red (2026-12-03, a-land-gate-runs-on-
# after-its-first-red — section T, 222 checks in all): a land, which holds
# the turn, asks neither release nor the Android check after debug's red
# and names both as unasked; `crate`, which holds none, still runs past
# every red. ⚠️The script before THIS fails 4 of the 6 there: its land
# runs release and the Android check on after debug's red.
# 🆕And the trunk's own packages (2026-12-04, a-landing-that-changes-the-
# lock-leaves-the-main-checkout-unresolved — section 2, 238 checks in
# all): a land, a bundle or a sync that moves the trunk's pubspec
# resolves the trunk again, offline, and one that moves neither file asks
# nothing; a trunk that does not resolve keeps the land and says so. The
# stand-in `flutter` writes the app's resolution when its offline `pub
# get` passes, as pub does. ⚠️The script before THIS fails 8 of the 16
# there: it resolves nothing in the trunk, so the studio on it reads the
# old list.
# 🆕And the line is a bundle (2026-12-16, the-land-turn-takes-every-waiting-
# lane-as-one-bundle — section 3, 328 checks in all): the land that takes
# the turn takes the lanes of the lands waiting in the line into its
# bundle, under one run of the gates, and the trunk's log names them all;
# each land taken is told what became of its lanes and ends as its own
# land would — a red one on 1, one left out back in the line to land
# alone; a ticket that names no lane (a land the script before began) and
# a lane holding work nobody committed are not taken. ⚠️The script before
# THIS fails 10 of the 30 there: it takes nothing from the line, and every
# land lands alone.
# 🆕And the lease (same day, a-landing-drops-an-offer-sent-again-while-it-
# waited — section D3, 334 checks in all): an offer sent again after the
# land asked the mirror what it held, and before the land took it off,
# stays there — the `git` in front of the real one makes that send in that
# very gap — and the next receive lands it. ⚠️A land whose delete holds no
# lease fails 4 of the 6 there, and section D2 none: it takes the new
# offer off, and nothing lands it.
# 🆕And the green half (2026-12-20, a-green-half-waits-for-the-whole-search
# — section 4, 355 checks in all): each green half of a red bundle merges
# before the next run of the gates; a land killed under them leaves the
# lanes it had taken to the next land's bundle, each landing its own
# commits alone, a later one of its session's with them; and gates that
# could not run send them on one by one, as before.
# 🆕And the clearing (2026-12-28, the-landing-turn-is-held-while-landed-
# lanes-are-cleared — section 5, 12 checks): what landed is cleared once the
# turn is free, a land whose lane another one took ends when that lane is
# gone, a lane written in since it landed stays, and the mirror is told of a
# whole bundle in one call. ⚠️The script before THIS fails 4 of them.
# 🆕And the hold (2026-12-29, a-landing-can-begin-while-master-stands-still
# — section 6): while the trunk stands still nothing merges but the lanes
# let through by name — not a land that comes, not one whose gates ran as the
# hold was put, not one waiting in the line — and each is told why.
#
# usage: bash tool/lane_test.sh [<another lane.sh to try>]
SCRIPT="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lane.sh}"
E="$(mktemp -d "${TMPDIR:-/tmp}/lane-test.XXXXXX")" || exit 2
trap 'rm -rf "$E"' EXIT
# ⛔A TEMP FOLDER WRITTEN C:/… TURNS EVERY STAND-IN OFF: its colon splits
# the PATH below, the real flutter and dart answer, and a run is red
# everywhere for that alone (2026-12-04: 145 of 238, the script under test
# and the one before alike). /c/… is the same folder.
case "$E" in *:*) echo "lane_test: TMPDIR is $TMPDIR — write it /c/…, a colon splits PATH" >&2; exit 2 ;; esac
mkdir -p "$E/bin"
export LANE_TEST_LOG="$E/flutter.log" LANE_TEST_HOME="$E/home"; : > "$LANE_TEST_LOG"
# The board is this test's own word alone (LANE_TEST_MAC, `dart` below), and
# no lane firm here waits for the Mac but the one that is asked to (T5).
unset ANICEL_BOARD; export LANE_MAC_ROUNDS=0
cat > "$E/bin/flutter" <<'EOF'
#!/bin/bash
echo "$(basename "$PWD") flutter $*" >> "$LANE_TEST_LOG"
[ -z "${LANE_TEST_PRIORITY:-}" ] || echo "$1 $(powershell.exe -NoProfile -Command \
  "(Get-Process -Id $(cat /proc/$$/winpid)).PriorityClass" | tr -d '\r')" >> "$LANE_TEST_LOG.priority"
# A `pub get` not offline, and an analyze or a test that runs one itself,
# could download: each is written down where no section clears it. When
# LANE_TEST_FLUTTER says absent, a package of the app is not in the cache,
# and an offline `pub get` of the app fails as pub does; absent_package, of
# a package the app does not depend on; absent_trunk, of that one in the
# trunk alone; absent_trunk_app, of the app in the trunk alone.
case " $* " in
  *" pub get "*) case " $* " in
      *" --offline "*)
        where=app dir=. prev=
        for arg in "$@"; do [ "$prev" = --directory ] && { where=package; dir="$arg"; }; prev="$arg"; done
        case "${LANE_TEST_FLUTTER:-ok}:$where:$(basename "$PWD")" in
          absent:app:*|absent_package:package:*|absent_trunk:package:home|absent_trunk_app:app:home)
            echo "Because app depends on args any which doesn't exist (could not find package args in cache), version solving failed."
            exit 69 ;;
        esac
        # As pub: its list is written where there is none, and otherwise
        # only when it changed — LANE_TEST_PUB=unchanged says it did not.
        # ↩️Until 2026-12-18 this wrote the app's list on every `pub get`,
        # which no pub does — and so hid the bug of card a-landing-that-
        # changes-the-lock-leaves-the-main-checkout-unresolved (관제 that
        # day): the trunk's rule 「pubspec newer than package_config.json」
        # stayed true for good once pub had nothing to write, and every land
        # resolved the user's studio checkout again (section 2, 🆕).
        if [ ! -e "$dir/.dart_tool/package_config.json" ] || [ "${LANE_TEST_PUB:-}" != unchanged ]; then
          mkdir -p "$dir/.dart_tool"; : > "$dir/.dart_tool/package_config.json"
        fi ;;
      *) echo "could download: flutter $*" >> "$LANE_TEST_LOG.downloads" ;;
    esac ;;
  *" --no-pub "*) ;;
  " analyze "*|" test "*) echo "could download: flutter $*" >> "$LANE_TEST_LOG.downloads" ;;
esac
# LANE_TEST_MADE makes a test leave behind what flutter leaves of a run that
# was cut, and says where.
[ -n "${LANE_TEST_MADE:-}" ] && [ "$1" = test ] && {
  mkdir -p "$TMP/flutter_tools.x"; echo "$TMP|$TEMP|$TMPDIR" >> "$LANE_TEST_LOG.made"; }
# LANE_TEST_SLOW makes analyze take that many seconds, whatever else it does.
[ -n "${LANE_TEST_SLOW:-}" ] && [ "$1" = analyze ] && sleep "$LANE_TEST_SLOW"
case "${LANE_TEST_FLUTTER:-ok}" in
  slow) [ "$1" = analyze ] && sleep 5 ;;
  red) [ "$1" = analyze ] && { echo "1 issue found. (ran in 0.1s)"; exit 1; } ;;
  # Cut short before it said a word — each time, or the first alone.
  cut) [ "$1" = analyze ] && exit 127 ;;
  cut_once) [ "$1" = analyze ] && [ "$(grep -c 'flutter analyze' "$LANE_TEST_LOG")" -lt 2 ] && exit 127 ;;
  edit) [ "$1" = analyze ] && echo edited >> a.txt ;;
  commit) [ "$1" = analyze ] && { echo x >> during.txt; git add during.txt; git commit -q -m "during the gates"; } ;;
  # Till the tests have begun, or a minute: three seconds were over before
  # them on a full machine.
  together) [ "$1" = analyze ] && { for i in $(seq 240); do grep -q 'test/architecture' "$LANE_TEST_LOG" && break; sleep 0.25; done; echo "$(basename "$PWD") analyze done" >> "$LANE_TEST_LOG"; } ;;
  red_arch) [ "$1" = test ] && { echo "[E] the red one"; exit 1; } ;;
  red_named) [ "$1" = test ] && { echo "[E] one that came back green"; echo "[affected] FAILED — batch(es) 1 of 2, exit 1"
    echo "[affected] RED test/a_test.dart · it is red — Expected: true"; echo "[affected] RED test/b_test.dart · and this — late"; exit 1; } ;;
  # Every test passed and the run still ended red (the Surface, 12-01).
  red_quiet) [ "$1" = test ] && { echo "00:42 +689: All tests passed!"; exit 79; } ;;
  red_with) [ "$1" = analyze ] && [ -f breaks.txt ] && { echo "1 issue found."; exit 1; } ;;
esac
exit 0
EOF
# `dart` writes down what it was asked. Asked for the room
# (tool/flutter_room.dart) it answers what LANE_TEST_ROOM says — `full` is
# no room the first time and room after, `blind` cannot measure, anything
# else is room; asked for any other tool it only succeeds.
cat > "$E/bin/dart" <<'EOF'
#!/bin/bash
echo "$(basename "$PWD") dart $(basename "$1")${2:+ $2}" >> "$LANE_TEST_LOG"
# Asked which crates a build takes, it is the real tool: its list is what
# refusal 8 is checked for.
[ "$(basename "$1")" = crates_for_host.dart ] && exec "$LANE_TEST_DART" "$@"
if [ "$(basename "$1")" = affected_tests.dart ]; then
  # A gate's structure tests (gates, lane.sh): what flutter would be asked.
  case " $* " in *" --outside-the-line "*)
    echo "$(basename "$PWD") ${ANICEL_WHOLE:-no reason}" >> "$LANE_TEST_LOG.structure"
    # Red in LANE_TEST_WORDS — in the trunk's own checkout, LANE_TEST_TRUNK_WORDS
    # — it writes them where `--red-words` says.
    words= prev=; for a in "$@"; do [ "$prev" = --red-words ] && words="$a"; prev="$a"; done
    case "$PWD" in
      *-trunk) said="${LANE_TEST_TRUNK_WORDS:-}"; echo "$(git rev-parse HEAD)" >> "$LANE_TEST_LOG.trunk" ;;
      *) said="${LANE_TEST_WORDS:-}" ;;
    esac
    # Red only where LANE_TEST_RED_WHERE is: what w2 wrote, or breaks.txt.
    case "${LANE_TEST_RED_WHERE:-}" in
      w2) grep -q "w2 wrote" test/t_test.dart 2>/dev/null || said= ;;
      breaks) [ -f breaks.txt ] || said= ;;
      grown) [ -f grown.txt ] || said= ;;
      w6w7) grep -q "w6 wrote" test/t_test.dart 2>/dev/null || [ -f test/w7_test.dart ] || said= ;;
      unlowered) ! grep -q "lowered" test/t8_test.dart 2>/dev/null || said= ;;
    esac
    [ -z "$said" ] || { printf '%b' "$said" > "$words"; echo "[affected] RED $(head -1 "$words" | tr '\t' ' ')"; exit 1; }
    exec flutter test --no-pub test/architecture ;;
  esac
  shift; echo "$(basename "$PWD") $*" >> "$LANE_TEST_LOG.affected"
  # The near ones a land's gate would ask: LANE_TEST_NEAR of them.
  # And asked of a list, what is not green with its inputs: all of it, or
  # nothing where LANE_TEST_TRUNK_GREEN is set.
  case " $* " in *" --list --bundle --files-from "*) [ -n "${LANE_TEST_TRUNK_GREEN:-}" ] || cat "${@: -1}"; exit 0 ;; esac
  case " $* " in *" --list "*) [ -z "${LANE_TEST_PAST:-}" ] || echo "[affected] read by every test, asked of their own readers: $LANE_TEST_PAST"
    [ -z "${LANE_TEST_UNCHOSEN:-}" ] || { echo "$LANE_TEST_UNCHOSEN"; exit 1; }
    for i in $(seq "${LANE_TEST_NEAR:-0}"); do echo "test/near${i}_test.dart"; done; exit 0 ;; esac
  [ "${LANE_TEST_AFFECTED:-ok}" = red ] && exit 1
  # It measures for five minutes where what goes next is measured.
  case "${LANE_TEST_AFFECTED:-ok}:$PWD" in slow:*next-in-line) exec sleep 300 ;; esac
  exit 0
fi
# The machine's line runs what it is given (`firm`'s analysis).
if [ "$(basename "$1")" = test_queue.dart ]; then
  shift; [ "$1" = --free-memory ] && { cat "$LANE_TEST_LOG.free" 2>/dev/null || echo "${LANE_TEST_FREE:-}"; exit 0; }
  [ "$1" = timeout ] && shift 2
  [ "$1" = flutter ] && exec "$@"
  # A near analysis: what it was asked of, red as the whole one is.
  [ "$1" = dart ] && { echo "$(basename "$PWD") $*" >> "$LANE_TEST_LOG"; [ "${LANE_TEST_FLUTTER:-ok}" = red ] && exit 1; }
  exit 0
fi
# What a near analysis is asked of: LANE_TEST_READERS, or one file.
[ "$(basename "$1")" = near_analysis.dart ] && { printf '%b\n' "${LANE_TEST_READERS:-lib/near.dart}"; exit 0; }
# What a tool tells the board.
[ "$(basename "$1")" = board_say.dart ] && { cat "$3" >> "$LANE_TEST_LOG.board"; exit 0; }
# The commits a Mac told the board it is green on.
[ "$(basename "$1")" = apple_answer.dart ] && { cat "$LANE_TEST_MAC" 2>/dev/null; exit 0; }
# A ratchet that got better (tool/mend_ratchets.dart): in LANE_TEST_LOWERS.
if [ "$(basename "$1")" = mend_ratchets.dart ]; then
  [ -n "${LANE_TEST_LOWERS:-}" ] || exit 1
  echo lowered >> "$2/$LANE_TEST_LOWERS"; echo "$LANE_TEST_LOWERS"; exit 0
fi
# What a lane decides by itself (tool/decided_by_the_user.dart).
[ "$(basename "$1")" = decided_by_the_user.dart ] && { [ -z "${LANE_TEST_DECIDES:-}" ]; exit; }
[ "$(basename "$1")" = flutter_room.dart ] || exit 0
case "${LANE_TEST_ROOM:-ok}" in
  full) mkdir "$LANE_TEST_LOG.asked" 2>/dev/null && { echo "runs=4 free_gb=9 room=no"; exit 1; } ;;
  blind) echo "flutter_room: this machine could not be measured" >&2; exit 2 ;;
esac
echo "runs=0 free_gb=9 room=yes"
exit 0
EOF
# `cargo` writes down which lane it ran in — the crate is three folders
# down — and fails when LANE_TEST_CARGO says red. Green, it answers as a
# workspace of two crates does: two tests, then a doc-test run of none —
# or, when LANE_TEST_CARGO says empty, the doc-tests alone. When it says
# absent, a crate is not downloaded: offline it fails as cargo does, and
# online it downloads — which it writes down where no section clears it.
# When it says redgate, the landing's build of the tests fails alone.
cat > "$E/bin/cargo" <<'EOF'
#!/bin/bash
# The build before a test is cargo_turn.sh's (cargo_turn_test.sh, 21): it
# stands, and is none of the runs counted here — but where a crate is not
# downloaded, which it is the first to say.
case " $* " in
  *" --target "*) ;;
  *" --no-run "*) [ "${LANE_TEST_CARGO:-ok}" = absent ] || exit 0 ;;
esac
echo "$(basename "$(dirname "$(dirname "$(dirname "$PWD")")")") cargo $*" >> "$LANE_TEST_LOG"
# Asked for a target, it writes down the C compiler and archiver it was
# handed for Android.
case " $* " in *" --target "*)
  echo "$(basename "$(dirname "$(dirname "$(dirname "$PWD")")")") cc ${CC_aarch64_linux_android##*/} ar ${AR_aarch64_linux_android##*/}" \
    >> "$LANE_TEST_LOG" ;;
esac
# Asked for the members' manifests, it answers as the absent lane's
# workspace would: one member, one of its dependencies for Android and one
# for Windows.
if [ "$1" = metadata ]; then
  printf '%s\n' '{"packages":[{"name":"gpu_engine","version":"0.1.0","dependencies":[' \
    '{"name":"cpal","kind":null,"target":null},{"name":"have","kind":null,"target":null},' \
    '{"name":"fx_wgsl","kind":null,"target":null},{"name":"have-git","kind":null,"target":null},' \
    '{"name":"android-only","kind":null,"target":"cfg(target_os = \"android\")"},' \
    '{"name":"windows-only","kind":null,"target":"cfg(windows)"}]}]}'
  exit 0
fi
if [ "${LANE_TEST_CARGO:-ok}" = absent ]; then
  case " $* " in
    *" --offline "*|*" --frozen "*)
      printf 'error: failed to download `cpal v0.18.2`\n\nCaused by:\n'
      echo "  attempting to make an HTTP request, but --offline was specified"
      exit 101 ;;
    *) echo "downloaded cpal v0.18.2: cargo $*" >> "$LANE_TEST_LOG.downloads" ;;
  esac
fi
# When it says hang, its tests hang as behind-at-rest's did (2026-12-15):
# two say they ran past 60 seconds, and the time goes in a process it
# started — whose pid, and its own, it writes down.
if [ "${LANE_TEST_CARGO:-ok}" = hang ] && [ "$1" = test ]; then
  echo "running 2 tests"
  echo "test grid::a_stuck_test has been running for over 60 seconds"
  echo "test grid::one_behind_it has been running for over 60 seconds"
  echo "$$" > "$LANE_TEST_LOG.hung"
  sleep 300 &
  echo "$!" >> "$LANE_TEST_LOG.hung"
  wait
  exit 0
fi
# Each run of the tests says whether a land held the turn meanwhile.
[ "$1" = test ] && { [ -d "$LANE_TEST_HOME/.git/lane-land.turn" ] && echo in || echo out; } >> "$LANE_TEST_LOG.turn"
# red_with: red on an engine that holds breaks.rs, and on no other.
[ "${LANE_TEST_CARGO:-ok}" = red_with ] && [ "$1" = test ] && [ -f breaks.rs ] && { echo "test grid ... FAILED"; exit 101; }
[ "${LANE_TEST_CARGO:-ok}" = red ] && { echo "test grid ... FAILED"; exit 101; }
if [ "${LANE_TEST_CARGO:-ok}" = redgate ] && [ "$1" = test ]; then
  case " $* " in *" --profile=gate "*) echo "test grid ... FAILED"; exit 101 ;; esac
fi
[ "${LANE_TEST_CARGO:-ok}" = empty ] || echo "test result: ok. 2 passed; 0 failed"
echo "test result: ok. 0 passed; 0 failed"
EOF
# `rustc` answers for a machine of its own: its host, and its cfg.
cat > "$E/bin/rustc" <<'EOF'
#!/bin/bash
case "$*" in
  -vV) printf 'rustc 1.0.0\nhost: x86_64-lane-test\n' ;;
  "--print cfg") printf 'target_os="windows"\nwindows\n' ;;
  *) exit 1 ;;
esac
EOF
# `git` writes down every call that reaches the mirror (the remote named
# backup) and whether it was let ask for a login, then hands every call,
# that one too, to the real git.
# Told LANE_TEST_SEND_AGAIN="<branch> <worktree>", it first sends that
# worktree's commit to the mirror as <branch> when a call comes to take
# <branch> off it: a send made after the land asked what the branch held
# and before it took it off — the race, every time (section D3).
# Told LANE_TEST_CLEARING=<file>, it writes there, at each landed branch that
# goes, whether the landing turn was held — after which LANE_TEST_WRITES_IN
# is a file somebody writes, and LANE_TEST_CLEARS_IN how long the clearing
# takes a lane, in seconds (section 5).
REAL_GIT="$(command -v git)"
cat > "$E/bin/git" <<EOF
#!/bin/bash
case " \$* " in *" backup "*)
  case " \$* " in *" push "*|*" fetch "*|*" ls-remote "*)
    echo "\$* prompt=\${GIT_TERMINAL_PROMPT:-} gcm=\${GCM_INTERACTIVE:-}" >> "\$LANE_TEST_LOG.mirror" ;;
  esac
  if [ -n "\${LANE_TEST_SEND_AGAIN:-}" ]; then
    case " \$* " in *" push "*" --delete \${LANE_TEST_SEND_AGAIN%% *} "*)
      "$REAL_GIT" -C "\${LANE_TEST_SEND_AGAIN#* }" push -q --force "$E/mirror.git" \\
        "HEAD:refs/heads/\${LANE_TEST_SEND_AGAIN%% *}" ;;
    esac
  fi ;;
*" branch -d work/"*)
  if [ -n "\${LANE_TEST_CLEARING:-}" ]; then
    ls -d "$E/home/.git/lane-land.turn" >/dev/null 2>&1 \\
      && echo held >> "\$LANE_TEST_CLEARING" || echo free >> "\$LANE_TEST_CLEARING"
    [ -z "\${LANE_TEST_WRITES_IN:-}" ] || echo "typed after it landed" > "\$LANE_TEST_WRITES_IN"
    sleep "\${LANE_TEST_CLEARS_IN:-0}"
  fi ;;
esac
exec "$REAL_GIT" "\$@"
EOF
chmod +x "$E/bin/flutter" "$E/bin/dart" "$E/bin/cargo" "$E/bin/git" \
  "$E/bin/rustc"
# The SDK's own dart, past its launcher, as tool/run.sh calls it: the
# launcher, with these stand-ins first on PATH, cannot tell its engine's
# version and runs nothing.
REAL_FLUTTER="$(command -v flutter)"
for LANE_TEST_DART in "${REAL_FLUTTER%/*}/cache/dart-sdk/bin/dart.exe" \
  "${REAL_FLUTTER%/*}/cache/dart-sdk/bin/dart" "$(command -v dart)"; do
  [ -x "$LANE_TEST_DART" ] && break
done
export LANE_TEST_DART
export PATH="$E/bin:$PATH"
# The machine's folder (tool/machine_folder.sh), the run's own: the crate
# greens kept there would answer for the next run's scratch commits, which
# are the same bytes every time.
export LOCALAPPDATA="$E/cache"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
# What a whole run is asked for (tool/whole_run.sh); section T3 asks without.
export ANICEL_WHOLE="lane_test.sh"
unset LANE_LUMP GITHUB_ACTIONS LANE_LAND_TURN
FAILS=0
say() { echo; echo "== $*"; }
check() {  # check <what> <got> <want>
  if [ "$2" = "$3" ]; then echo "  ok   $1"; else echo "  FAIL $1 — got [$2], want [$3]"; FAILS=$((FAILS + 1)); fi
}
has() {  # has <what> <text> <needle>
  case "$2" in *"$3"*) echo "  ok   $1" ;; *) echo "  FAIL $1 — [$3] not in: $2"; FAILS=$((FAILS + 1)) ;; esac
}
lacks() {
  case "$2" in *"$3"*) echo "  FAIL $1 — [$3] in: $2"; FAILS=$((FAILS + 1)) ;; *) echo "  ok   $1" ;; esac
}
out() {  # out <dir> <lane.sh args...>: the command's output and exit, on one line
  local d=$1; shift
  (cd "$d" && bash tool/lane.sh "$@" 2>&1 | grep -v "^Preparing worktree" | tr '\n' ' '; echo "[exit ${PIPESTATUS[0]}]")
}
# What went together, in its order, of what `out` gives as one line.
firms() { sed 's/ lane: /\nlane: /g' <<<"$O" | sed -n 's/^lane: firm — //p' | tr '\n' '|'; }
# Whether the lane $1 landed: its worktree goes with it.
went() { [ ! -e "$HW/lane-$1" ] && echo gone || echo stands; }
quiet() { local d=$1; shift; (cd "$d" && bash tool/lane.sh "$@" >/dev/null 2>&1); }
# Whether process $1, written down as running $2 (a word of its command
# line), runs on. ⚠️A pid alone is not that process (관제 2026-12-16, card
# the-build-hook-s-own-cargo-has-no-ceiling): the system gives a gone
# process's pid to the next one, and the check of a pid alone below went
# red once with a second run of this beside it, never in 80 alone.
runs_as() {
  kill -0 "$1" 2>/dev/null || return 1
  { tr '\0' ' ' <"/proc/$1/cmdline" 2>/dev/null || ps -p "$1" -o args= 2>/dev/null; } \
    | grep -q -- "$2"
}
# Whether it is gone — given 3 s: a process ended goes a moment after, not
# at once (Windows' TerminateProcess returns before it is done).
gone() {
  [ -n "$1" ] || return 1
  local _
  for _ in $(seq 15); do
    runs_as "$1" "$2" || return 0
    sleep 0.2
  done
  return 1
}
gates_run() { grep -c "flutter analyze\|flutter test.* test/architecture" "$LANE_TEST_LOG"; }
# The classes the gates' own flutter ran in: a land resolves packages with
# flutter too, and that is none of them.
gates_class() { sed -n 's/^\(analyze\|test\) //p' "$LANE_TEST_LOG.priority" 2>/dev/null | sort -u | tr '\n' ' '; }
mirror_heads() { git -C "$E/mirror.git" for-each-ref --format='%(refname:short)' refs/heads | tr '\n' ' '; }
commit() { echo "$3" > "$1/$2"; git -C "$1" add "$2" 2>/dev/null; git -C "$1" commit -q -m "$3" 2>/dev/null; }
stamp() { git -C "$1" rev-parse -q --verify "refs/lane-gated/$2" 2>/dev/null || echo none; }
AW="$E/away/.claude/worktrees"; HW="$E/home/.claude/worktrees"

git init -q --bare "$E/mirror.git"
git init -q -b master "$E/home" 2>/dev/null
mkdir -p "$E/home/tool"; cp "$SCRIPT" "$E/home/tool/lane.sh"; echo one > "$E/home/a.txt"
# The launcher the gates ask the room through, and the stamp law it reads.
# No tool sources beside them, so it hands every call to the stand-in `dart`.
# And the turn every cargo building in the shared target takes, and what
# works out the crates a build takes, with the bracket reading it cuts a
# cfg by.
cp "$(dirname "${BASH_SOURCE[0]}")/run.sh" "$(dirname "${BASH_SOURCE[0]}")/exe_stamp.sh" \
  "$(dirname "${BASH_SOURCE[0]}")/machine_folder.sh" "$(dirname "${BASH_SOURCE[0]}")/measure_window.sh" \
  "$(dirname "${BASH_SOURCE[0]}")/nap.sh" \
  "$(dirname "${BASH_SOURCE[0]}")/at_idle.sh" "$(dirname "${BASH_SOURCE[0]}")/end_tree.sh" "$(dirname "${BASH_SOURCE[0]}")/cargo_turn.sh" "$(dirname "${BASH_SOURCE[0]}")/build_floor.sh" \
  "$(dirname "${BASH_SOURCE[0]}")/crate_greens.sh" "$(dirname "${BASH_SOURCE[0]}")/whole_run.sh" \
  "$(dirname "${BASH_SOURCE[0]}")/landing_steps.tsv" \
  "$(dirname "${BASH_SOURCE[0]}")/crates_for_host.dart" \
  "$(dirname "${BASH_SOURCE[0]}")/source_brackets.dart" "$E/home/tool/"
# And the packages the app does not depend on, with one to resolve — and
# whether a folder's packages moved since they were last resolved.
cp "$(dirname "${BASH_SOURCE[0]}")/resolve_packages.sh" "$(dirname "${BASH_SOURCE[0]}")/pub_moved.sh" "$E/home/tool/"
mkdir -p "$E/home/packages/gpu_engine/rust"; echo "name: gpu_engine" > "$E/home/packages/gpu_engine/pubspec.yaml"
# The engine has the landing's one build (gate_builds, lane.sh).
printf '[profile.gate]\ninherits = "release"\n' > "$E/home/packages/gpu_engine/rust/Cargo.toml"
# The app's minSdk, and an SDK of the run's own whose newest NDK has that
# API's clang and llvm-ar: the crate's Android check takes them (ndk_tools,
# bdf9d2d5f), and with none here every crate land was refused as a machine
# without an NDK — lane_test red from 12-10 to 12-15 (card
# lane-test-has-been-red-since-the-ndk-check). The older NDK has no tools:
# only a version sort puts 27 after 9.
mkdir -p "$E/home/android/app"
printf 'android {\n    defaultConfig {\n        minSdk = 24\n    }\n}\n' \
  > "$E/home/android/app/build.gradle.kts"
mkdir -p "$E/sdk/ndk/9.0.0/toolchains/llvm/prebuilt/lane-test/bin" \
  "$E/sdk/ndk/27.0.0/toolchains/llvm/prebuilt/lane-test/bin"
touch "$E/sdk/ndk/27.0.0/toolchains/llvm/prebuilt/lane-test/bin/aarch64-linux-android24-clang" \
  "$E/sdk/ndk/27.0.0/toolchains/llvm/prebuilt/lane-test/bin/llvm-ar"
export ANDROID_HOME="$E/sdk"; unset ANDROID_SDK_ROOT
printf '.claude/\nbuild/\n.dart_tool/\n' > "$E/home/.gitignore"
git -C "$E/home" add -f tool/lane.sh tool/run.sh tool/exe_stamp.sh tool/machine_folder.sh tool/measure_window.sh tool/nap.sh tool/at_idle.sh tool/end_tree.sh tool/cargo_turn.sh tool/build_floor.sh \
  tool/crate_greens.sh tool/whole_run.sh tool/landing_steps.tsv tool/crates_for_host.dart tool/source_brackets.dart tool/resolve_packages.sh tool/pub_moved.sh \
  packages/gpu_engine/pubspec.yaml packages/gpu_engine/rust/Cargo.toml android/app/build.gradle.kts a.txt .gitignore 2>/dev/null
git -C "$E/home" commit -q -m first
git -C "$E/home" remote add backup "$E/mirror.git"
quiet "$E/home" backup
git clone -q -o backup "$E/mirror.git" "$E/away"
git -C "$E/away" config anicel.machine surface11

say "A away: gate runs the land's gates on the lane as it stands and stamps the commit"
quiet "$E/away" open fix; commit "$AW/lane-surface11-fix" a.txt "fix it"
HEAD_FIX=$(git -C "$AW/lane-surface11-fix" rev-parse HEAD)
check "no stamp before the gate" "$(stamp "$E/away" surface11/fix)" none
N=$(gates_run); O=$(out "$E/away" gate fix)
has "gate says what it stamped" "$O" "gated work/surface11/fix at ${HEAD_FIX:0:10}"
check "both gates ran, once each" "$(( $(gates_run) - N ))" 2
check "the stamp names the lane's commit" "$(stamp "$E/away" surface11/fix)" "$HEAD_FIX"
check "the stamp is no branch" "$(git -C "$E/away" branch --list '*gated*' | wc -l | tr -d ' ')" 0

say "B a gate that fails, or a lane that moved under its gates, stamps nothing"
quiet "$E/away" open bad; commit "$AW/lane-surface11-bad" b.txt "bad"
O=$(LANE_TEST_FLUTTER=red out "$E/away" gate bad)
has "a red gate refuses" "$O" "[exit 1]"
check "and stamps nothing" "$(stamp "$E/away" surface11/bad)" none
O=$(LANE_TEST_FLUTTER=commit out "$E/away" gate bad)
has "a commit made while the gates ran is refused (refusal 7)" "$O" "got a commit while its gates ran"
has "and says which command to run again" "$O" "Run gate again"
check "and stamps nothing" "$(stamp "$E/away" surface11/bad)" none
O=$(LANE_TEST_FLUTTER=edit out "$E/away" gate bad)
has "an edit made while the gates ran is refused (refusal 7)" "$O" "was edited while its gates ran"
check "and stamps nothing" "$(stamp "$E/away" surface11/bad)" none
git -C "$AW/lane-surface11-bad" checkout -q -- . 2>/dev/null
echo dirty > "$AW/lane-surface11-bad/b.txt"
O=$(out "$E/away" gate bad)
has "a lane with uncommitted changes is not gated at all" "$O" "uncommitted changes in the lane"
quiet "$E/away" drop bad

say "C the trunk moves; send no longer asks the lane to sit on top of it, and carries the stamp"
quiet "$E/home" open own; commit "$HW/lane-own" c.txt "own work"; quiet "$E/home" land own
O=$(out "$E/away" send fix)
has "send goes through though the trunk moved" "$O" "sent work/surface11/fix"
has "and says the lane was gated here" "$O" "gated here at that commit"
has "the offer is on the mirror" "$(mirror_heads)" "sent/surface11/fix"
has "and its stamp beside it" "$(mirror_heads)" "gated/surface11/fix"
check "the mirror's stamp names the offered commit" "$(git -C "$E/mirror.git" rev-parse gated/surface11/fix)" "$HEAD_FIX"

say "D home: the trunk moved since the lane was gated — rebased and measured ONCE, as before"
quiet "$E/home" receive surface11/fix
check "receive brings the stamp" "$(stamp "$E/home" surface11/fix)" "$HEAD_FIX"
N=$(gates_run); O=$(out "$E/home" land surface11/fix)
has "it lands" "$O" "merged work/surface11/fix"
lacks "and does not claim it was already measured" "$O" "not measured again"
check "the gates ran once here" "$(( $(gates_run) - N ))" 2
lacks "the offer left the mirror" "$(mirror_heads)" "sent/surface11/fix"
lacks "and its stamp" "$(mirror_heads)" "gated/surface11/fix"
check "and the stamp left this machine" "$(stamp "$E/home" surface11/fix)" none
quiet "$E/away" sync

say "D2 an offer SENT AGAIN while its land waited stays on the mirror, with its stamp, for the next receive — the copy the trunk holds all of goes"
quiet "$E/away" open again; commit "$AW/lane-surface11-again" a2.txt "first"
quiet "$E/away" backup
git -C "$AW/lane-surface11-again" commit -q --amend -m "first, said again"
quiet "$E/away" send again
quiet "$E/home" receive surface11/again
commit "$AW/lane-surface11-again" a3.txt "a fix sent while the land waited"
quiet "$E/away" gate again; quiet "$E/away" send again
AGAIN=$(git -C "$AW/lane-surface11-again" rev-parse HEAD)
O=$(out "$E/home" land surface11/again)
has "the commit received lands" "$O" "merged work/surface11/again"
has "and says the offer stays" "$O" "sent/surface11/again on backup is at ${AGAIN:0:10}, which master does not hold — it stays"
check "the offer sent again is still on the mirror" "$(git -C "$E/mirror.git" rev-parse -q --verify sent/surface11/again)" "$AGAIN"
check "with its stamp" "$(git -C "$E/mirror.git" rev-parse -q --verify gated/surface11/again)" "$AGAIN"
lacks "the copy the trunk holds left it — backed up before an amend, a commit this machine never had" "$(mirror_heads)" "work/surface11/again"
check "incoming offers it again" "$(cd "$E/home" && bash tool/lane.sh incoming | grep -c '^surface11/again$')" 1
quiet "$E/home" receive surface11/again
O=$(out "$E/home" land surface11/again)
has "the next receive lands what was sent again" "$O" "merged work/surface11/again"
check "the fix is on master" "$(cat "$E/home/a3.txt" 2>/dev/null)" "a fix sent while the land waited"
lacks "and now the offer left the mirror" "$(mirror_heads)" "sent/surface11/again"
lacks "and its stamp" "$(mirror_heads)" "gated/surface11/again"
quiet "$E/away" sync

say "D3 an offer sent again AFTER the land asked what it held, and BEFORE the land took it off, stays — the lease is on the commit asked about"
quiet "$E/away" open race; commit "$AW/lane-surface11-race" r1.txt "the commit received"
quiet "$E/away" send race
quiet "$E/home" receive surface11/race
commit "$AW/lane-surface11-race" r2.txt "a fix sent in the race"
RACE=$(git -C "$AW/lane-surface11-race" rev-parse HEAD)
O=$(LANE_TEST_SEND_AGAIN="sent/surface11/race $AW/lane-surface11-race" out "$E/home" land surface11/race)
has "the commit received lands" "$O" "merged work/surface11/race"
check "the offer sent in the race is still on the mirror" "$(git -C "$E/mirror.git" rev-parse -q --verify sent/surface11/race)" "$RACE"
check "incoming offers it again" "$(cd "$E/home" && bash tool/lane.sh incoming | grep -c '^surface11/race$')" 1
quiet "$E/home" receive surface11/race
O=$(out "$E/home" land surface11/race)
has "the next receive lands it" "$O" "merged work/surface11/race"
check "the fix is on master" "$(cat "$E/home/r2.txt" 2>/dev/null)" "a fix sent in the race"
lacks "and now the offer left the mirror" "$(mirror_heads)" "sent/surface11/race"
quiet "$E/away" sync

say "E home: a lane gated on its very commit, on a trunk that has not moved, lands UNMEASURED AGAIN"
quiet "$E/away" open two; commit "$AW/lane-surface11-two" d.txt "two"
quiet "$E/away" gate two; quiet "$E/away" send two
TWO=$(git -C "$AW/lane-surface11-two" rev-parse HEAD)
quiet "$E/home" receive surface11/two
N=$(gates_run); BEFORE=$(git -C "$E/home" rev-parse master)
O=$(out "$E/home" land surface11/two)
has "it says so" "$O" "not measured again"
has "and lands" "$O" "merged work/surface11/two"
check "no gate ran here" "$(( $(gates_run) - N ))" 0
check "master is the lane's commit itself — nothing was rebased" "$(git -C "$E/home" rev-parse master)" "$TWO"
check "the file is on master" "$(cat "$E/home/d.txt" 2>/dev/null)" "two"
quiet "$E/away" sync

say "F a stamp of an EARLIER commit vouches for nothing: it does not travel, and the gates run"
quiet "$E/away" open three; commit "$AW/lane-surface11-three" e.txt "three"
quiet "$E/away" gate three; quiet "$E/away" send three
has "the first offer carried its stamp" "$(mirror_heads)" "gated/surface11/three"
commit "$AW/lane-surface11-three" f.txt "one more commit after the gate"
O=$(out "$E/away" send three)
has "send says the lane is not gated" "$O" "not gated here"
lacks "the stale stamp left the mirror" "$(mirror_heads)" "gated/surface11/three"
quiet "$E/home" receive surface11/three
check "nothing vouches for it at home" "$(stamp "$E/home" surface11/three)" none
N=$(gates_run); O=$(out "$E/home" land surface11/three)
has "it lands" "$O" "merged work/surface11/three"
check "behind the gates, run here" "$(( $(gates_run) - N ))" 2
quiet "$E/away" sync

say "G a stamp left at home under a name does not vouch for a later lane of that name"
quiet "$E/away" open four; commit "$AW/lane-surface11-four" g.txt "four"; quiet "$E/away" send four
git -C "$E/home" update-ref refs/lane-gated/surface11/four "$(git -C "$E/home" rev-parse master)"
quiet "$E/home" receive surface11/four
check "receive clears what was there" "$(stamp "$E/home" surface11/four)" none
# …and one FORGED for the right commit by hand is believed: the stamp is the
# tool's word, and nothing here can tell a hand from the tool. Said, not hidden.
N=$(gates_run); O=$(out "$E/home" land surface11/four)
check "an unstamped lane is measured" "$(( $(gates_run) - N ))" 2
quiet "$E/away" sync

say "H unsend takes the stamp off the mirror with the offer; drop forgets the stamp"
quiet "$E/away" open five; commit "$AW/lane-surface11-five" h.txt "five"
quiet "$E/away" gate five; quiet "$E/away" send five
has "offered with its stamp" "$(mirror_heads)" "gated/surface11/five"
quiet "$E/away" unsend five
lacks "the offer is gone" "$(mirror_heads)" "sent/surface11/five"
lacks "and so is its stamp" "$(mirror_heads)" "gated/surface11/five"
check "the away machine keeps its own stamp" "$(stamp "$E/away" surface11/five)" "$(git -C "$AW/lane-surface11-five" rev-parse HEAD)"
quiet "$E/away" drop five
check "until the lane is dropped" "$(stamp "$E/away" surface11/five)" none

say "I home: a lane of its own, gated and then landed on an unmoved trunk, is not measured twice either"
quiet "$E/home" open six; commit "$HW/lane-six" i.txt "six"
quiet "$E/home" gate six
N=$(gates_run); O=$(out "$E/home" land six)
has "it says so" "$O" "not measured again"
check "no gate ran" "$(( $(gates_run) - N ))" 0
check "the stamp is gone with the lane" "$(stamp "$E/home" six)" none

say "J ONE LAND AT A TIME: two lands started together both land — the second waits, then rebases onto the first"
quiet "$E/home" open p; commit "$HW/lane-p" p.txt "p"
quiet "$E/home" open q; commit "$HW/lane-q" q.txt "q"
( LANE_TEST_FLUTTER=slow out "$E/home" land p > "$E/land_p.txt" ) &
sleep 1
( LANE_TEST_FLUTTER=slow out "$E/home" land q > "$E/land_q.txt" ) &
wait
P=$(cat "$E/land_p.txt"); Q=$(cat "$E/land_q.txt")
# q in line when p took the turn comes into p's bundle (3 THE LINE IS A
# BUNDLE); a moment later, it lands after p, alone. Either is one at a time.
check "p landed, alone or with q in its bundle" "$(printf '%s' "$P" | grep -cE 'merged (work/p |p q )')" 1
has "q landed" "$Q" "merged work/q"
has "q waited for its turn" "$Q" "another lane is landing"
lacks "nobody's fast-forward was refused" "$P$Q" "fast-forward refused"
check "master holds both" "$(ls "$E/home/p.txt" "$E/home/q.txt" 2>/dev/null | wc -l | tr -d ' ')" 2
check "the turn was given back" "$(ls -d "$E/home/.git/lane-land.turn" 2>/dev/null | wc -l | tr -d ' ')" 0

say "K a lander that was killed left its turn behind: the next land takes it over"
mkdir -p "$E/home/.git/lane-land.turn"; echo 999999 > "$E/home/.git/lane-land.turn/pid"
quiet "$E/home" open r; commit "$HW/lane-r" r.txt "r"
O=$(out "$E/home" land r)
has "it lands" "$O" "merged work/r"
check "and gives the turn back" "$(ls -d "$E/home/.git/lane-land.turn" 2>/dev/null | wc -l | tr -d ' ')" 0

say "L a land that is refused gives its turn back too"
quiet "$E/home" open s; commit "$HW/lane-s" s.txt "s"
O=$(LANE_TEST_FLUTTER=red out "$E/home" land s)
has "the red gate refuses the land" "$O" "analyze is not clean"
check "and the turn is free" "$(ls -d "$E/home/.git/lane-land.turn" 2>/dev/null | wc -l | tr -d ' ')" 0

say "M a LAND asks again too: a lane that moved under its gates is not merged"
quiet "$E/home" open t; commit "$HW/lane-t" t.txt "t"
BEFORE=$(git -C "$E/home" rev-parse master)
O=$(LANE_TEST_FLUTTER=commit out "$E/home" land t)
has "a commit made while the gates ran is refused (refusal 7)" "$O" "got a commit while its gates ran"
has "and says which command to run again" "$O" "Run land again"
check "master did not move" "$(git -C "$E/home" rev-parse master)" "$BEFORE"
O=$(LANE_TEST_FLUTTER=edit out "$E/home" land t)
has "an edit made while the gates ran is refused (refusal 7)" "$O" "was edited while its gates ran"
check "master did not move" "$(git -C "$E/home" rev-parse master)" "$BEFORE"
check "and the turn is free" "$(ls -d "$E/home/.git/lane-land.turn" 2>/dev/null | wc -l | tr -d ' ')" 0
git -C "$HW/lane-t" checkout -q -- . 2>/dev/null
O=$(out "$E/home" land t)
has "the lane lands once it is still" "$O" "merged work/t"

say "N away: a lane that landed is NOT let go while its worktree holds work nobody committed"
quiet "$E/away" sync
quiet "$E/away" open keep; commit "$AW/lane-surface11-keep" k.txt "keep"
quiet "$E/away" send keep
echo "typed after the send, never committed" > "$AW/lane-surface11-keep/draft.txt"
quiet "$E/home" receive surface11/keep; quiet "$E/home" land surface11/keep
O=$(out "$E/away" sync)
has "sync says the lane is kept, and why" "$O" "holds changes nobody committed"
has "and names what it holds" "$O" "draft.txt"
check "the lane is still there" "$(git -C "$E/away" branch --list 'work/surface11/keep' --format='%(refname:short)')" "work/surface11/keep"
check "and so is the uncommitted file" "$(cat "$AW/lane-surface11-keep/draft.txt" 2>/dev/null)" "typed after the send, never committed"
O=$(out "$E/away" open another)
check "another lane opened on that machine does not take it either" "$(cat "$AW/lane-surface11-keep/draft.txt" 2>/dev/null)" "typed after the send, never committed"
rm -f "$AW/lane-surface11-keep/draft.txt"
O=$(out "$E/away" sync)
has "once the worktree is clean the lane is let go" "$O" "keep landed — letting go"
check "and it is gone" "$(git -C "$E/away" branch --list 'work/surface11/keep' | wc -l | tr -d ' ')" 0

say "O ROOM FIRST: the gates ask the machine before they launch — a gate for a place, a land for the headroom alone"
asks() { grep -c " dart flutter_room.dart" "$LANE_TEST_LOG"; }
quiet "$E/home" open u; commit "$HW/lane-u" u.txt "u"
: > "$LANE_TEST_LOG"
quiet "$E/home" gate u
check "a gate asks for a place, before anything runs" "$(head -n 1 "$LANE_TEST_LOG")" "home dart flutter_room.dart"
commit "$HW/lane-u" u2.txt "u again"
: > "$LANE_TEST_LOG"
O=$(out "$E/home" land u)
check "a land asks for the headroom alone, before anything runs" "$(head -n 1 "$LANE_TEST_LOG")" "home dart flutter_room.dart --land"
has "and lands" "$O" "merged work/u"
quiet "$E/home" open v; commit "$HW/lane-v" v.txt "v"
quiet "$E/home" gate v
: > "$LANE_TEST_LOG"
quiet "$E/home" land v
check "a land that is not measured again asks nothing" "$(asks)" 0

say "P no room: the gates wait and launch nothing — and an instrument that cannot measure launches nothing either"
quiet "$E/home" open w; commit "$HW/lane-w" w.txt "w"
: > "$LANE_TEST_LOG"; rmdir "$LANE_TEST_LOG.asked" 2>/dev/null
O=$(LANE_TEST_ROOM=full out "$E/home" land w)
has "it says it is waiting" "$O" "no room for the gates yet"
has "and what it saw" "$O" "runs=4 free_gb=9 room=no"
check "it asked twice" "$(asks)" 2
check "and nothing ran between the two answers" "$(sed -n 2p "$LANE_TEST_LOG")" "home dart flutter_room.dart --land"
has "then it lands" "$O" "merged work/w"
quiet "$E/home" open x; commit "$HW/lane-x" x.txt "x"
BEFORE=$(git -C "$E/home" rev-parse master); N=$(gates_run)
O=$(LANE_TEST_ROOM=blind out "$E/home" land x)
has "a room that cannot be measured refuses the land" "$O" "could not be measured"
check "no gate ran" "$(( $(gates_run) - N ))" 0
check "master did not move" "$(git -C "$E/home" rev-parse master)" "$BEFORE"
check "the lane is kept" "$(git -C "$E/home" branch --list work/x --format='%(refname:short)')" "work/x"
check "and the turn is free" "$(ls -d "$E/home/.git/lane-land.turn" 2>/dev/null | wc -l | tr -d ' ')" 0

say "Q ONE CLASS UP: what a land's gates launch runs below Normal, above every lane's — and a gate's own at Idle"
if command -v powershell.exe >/dev/null 2>&1; then
  rm -f "$LANE_TEST_LOG.priority"
  O=$(LANE_TEST_PRIORITY=1 out "$E/home" land x)
  has "the lane lands" "$O" "merged work/x"
  check "and every gate of the land ran at BelowNormal (유저 2027-01-01)" "$(gates_class)" "BelowNormal "
  quiet "$E/home" open idle; rm -f "$LANE_TEST_LOG.priority"
  O=$(LANE_TEST_PRIORITY=1 out "$E/home" gate idle)
  has "a lane is gated" "$O" "gated work/idle"
  check "and its gates, holding no turn, ran at Idle" "$(gates_class)" "Idle "
  quiet "$E/home" drop idle
else
  echo "  (not Windows: nothing is lowered here)"
fi

say "R a backup that cannot reach the mirror SAYS so and fails — and a land whose copy fails has still landed"
git -C "$E/home" remote set-url backup "$E/nowhere.git"
O=$(out "$E/home" backup)
has "the trunk's push says it failed" "$O" "THE MIRROR PUSH FAILED"
lacks "and nothing is called mirrored" "$O" "lane: mirrored"
has "the command fails" "$O" "[exit 1]"
quiet "$E/home" open y; commit "$HW/lane-y" y.txt "y"
O=$(out "$E/home" land y)
has "a land still lands" "$O" "merged work/y"
has "and says its copy is missing" "$O" "THE MIRROR PUSH FAILED"
has "with a land's own exit" "$O" "[exit 0]"
git -C "$E/away" remote set-url backup "$E/nowhere.git"
quiet "$E/away" open z 2>/dev/null; commit "$AW/lane-surface11-z" z.txt "z"
O=$(out "$E/away" backup)
lacks "an away backup that cannot reach it calls nothing mirrored either" "$O" "lane: mirrored"
has "and fails" "$O" "[exit 1]"
git -C "$E/home" remote set-url backup "$E/mirror.git"
git -C "$E/away" remote set-url backup "$E/mirror.git"
O=$(out "$E/home" backup)
has "with the mirror back, a backup says what it copied" "$O" "lane: mirrored master and"
has "and succeeds" "$O" "[exit 0]"
check "the mirror has the trunk" "$(git -C "$E/mirror.git" rev-parse master)" "$(git -C "$E/home" rev-parse master)"
O=$(out "$E/away" backup)
has "and so does the away machine's, of its own lanes" "$O" "lane: mirrored"
has "which succeeds" "$O" "[exit 0]"

say "S TOGETHER: analyze and the architecture tests run side by side — and a red one is shown from what it left"
quiet "$E/home" open tg; commit "$HW/lane-tg" tg.txt "tg"
: > "$LANE_TEST_LOG"
O=$(LANE_TEST_FLUTTER=together out "$E/home" land tg)
has "it lands" "$O" "merged work/tg"
check "the architecture tests start while analyze still runs" \
  "$(grep -m1 -o 'test/architecture\|analyze done' "$LANE_TEST_LOG")" "test/architecture"
quiet "$E/home" open tr; commit "$HW/lane-tr" tr.txt "tr"
: > "$LANE_TEST_LOG"
O=$(LANE_TEST_FLUTTER=red out "$E/home" land tr)
has "a red analyze refuses the land" "$O" "analyze is not clean"
has "and says both gates' exit codes" "$O" "lane: the gates ended analyze=1 · architecture=0"
check "and analyze ran once" "$(grep -c 'flutter analyze' "$LANE_TEST_LOG")" 1
quiet "$E/home" open tc; commit "$HW/lane-tc" tc.txt "tc"
: > "$LANE_TEST_LOG"
O=$(LANE_TEST_FLUTTER=cut out "$E/home" land tc)
has "an analysis cut short each time refuses the land" "$O" "analyze is not clean"
check "asked twice, and no more" "$(grep -c 'flutter analyze' "$LANE_TEST_LOG")" 2
: > "$LANE_TEST_LOG"
O=$(LANE_TEST_FLUTTER=cut_once out "$E/home" land tc)
has "🚨cut short once, before it said a word, it is no red" "$O" "merged work/tc"
has "and its line says so" "$(tail -n 1 "$E/cache/anicel/landings.tsv")" " analyze_again=1 "
quiet "$E/home" open ta; commit "$HW/lane-ta" ta.txt "ta"
: > "$LANE_TEST_LOG"
O=$(LANE_TEST_FLUTTER=red_arch out "$E/home" land ta)
has "a red architecture test refuses the land" "$O" "the architecture gate is red"
has "and shows what failed" "$O" "[E] the red one"
check "and the architecture tests ran once" "$(grep -c 'flutter test.* test/architecture' "$LANE_TEST_LOG")" 1
O=$(LANE_TEST_FLUTTER=red_named out "$E/home" land ta)
has "one that names its reds is refused by their names" "$O" "the architecture gate is red — test/a_test.dart test/b_test.dart;"
has "with the reason of each" "$O" "RED test/a_test.dart · it is red — Expected: true"
check "and not with what came back green" "$(grep -c 'came back green' <<<"$O")" 0
quiet "$E/home" open tq; commit "$HW/lane-tq" tq.txt "tq"
O=$(LANE_TEST_FLUTTER=red_quiet out "$E/home" land tq)
has "an architecture run red with every test passed refuses the land" "$O" "the architecture gate is red"
has "and says the code it ended with — the one witness of such a run" "$O" "lane: the gates ended analyze=0 · architecture=79"

say "S2 WHAT THE GATES MAKE GOES WITH THEM: their tests make it in the gates' own folder, and what a land that was cut left goes at the next"
mkdir -p "$E/temp"; sleep 0 & GONE=$!; wait "$GONE"
mkdir -p "$E/temp/lane-gates-$GONE/made/flutter_tools.x" "$E/temp/lane-gates-$$/made" "$E/temp/flutter_tools.y"
quiet "$E/home" open tm; commit "$HW/lane-tm" tm.txt "tm"
rm -f "$LANE_TEST_LOG.made"
O=$(TMPDIR="$E/temp" LANE_TEST_MADE=1 out "$E/home" land tm)
has "it lands" "$O" "merged work/tm"
MADE="$(cat "$LANE_TEST_LOG.made" 2>/dev/null)"
check "every name of the temp folder is one of the gates' own" \
  "$(echo "$MADE" | sed "s#$E/temp/lane-gates-[0-9]*/made#own#g")" "own|own|own"
check "and it is gone with them" "$([ -n "$MADE" ] && [ ! -e "$(dirname "${MADE%%|*}")" ] && echo gone)" gone
check "what a land that is gone left is gone" "$([ -e "$E/temp/lane-gates-$GONE" ] && echo there || echo gone)" gone
check "one whose land lives stays" "$([ -d "$E/temp/lane-gates-$$/made" ] && echo there || echo gone)" there
check "and so does what is no gates' folder" "$([ -d "$E/temp/flutter_tools.y" ] && echo there || echo gone)" there

say "T REFUSAL 8: a lane pays for the crate IT changed — and a stamp made elsewhere does not answer for this machine's GPU"
cargo_runs() { grep -c "$1 cargo test" "$LANE_TEST_LOG"; }
quiet "$E/home" open dart4; commit "$HW/lane-dart4" d.txt "four Dart files"
quiet "$E/home" open kern; mkdir -p "$HW/lane-kern/packages/gpu_engine/rust"
commit "$HW/lane-kern" packages/gpu_engine/rust/k.wgsl "a kernel"
: > "$LANE_TEST_LOG"
O=$(out "$E/home" land kern)
has "a lane that changed the crate lands" "$O" "merged work/kern"
check "and its tests ran, in the one build a land asks (유저 2027-01-01)" \
  "$(cargo_runs lane-kern) $(grep -c 'lane-kern cargo test .*--profile=gate' "$LANE_TEST_LOG")" "1 1"
has "which says what passed in all the crates" "$O" "gate green (2 passed)"
check "and no other platform is asked of a shader" "$(grep -c 'lane-kern cargo check' "$LANE_TEST_LOG")" 0
quiet "$E/home" open nogate; commit "$HW/lane-nogate" packages/gpu_engine/rust/Cargo.toml "[workspace]"
: > "$LANE_TEST_LOG"
O=$(out "$E/home" gate nogate)
check "an engine without that build is asked in the two it stands for" \
  "$(grep -c 'lane-nogate cargo test .*--profile=dev' "$LANE_TEST_LOG") $(grep -c 'lane-nogate cargo test .*--release' "$LANE_TEST_LOG") $(grep -c 'lane-nogate cargo test .*--profile=gate' "$LANE_TEST_LOG")" "1 1 0"
quiet "$E/home" drop nogate
quiet "$E/home" open droid; mkdir -p "$HW/lane-droid/packages/gpu_engine/rust/src"
commit "$HW/lane-droid" packages/gpu_engine/rust/src/a.rs '#[cfg(target_os = "android")] fn a() {}'
: > "$LANE_TEST_LOG"
O=$(out "$E/home" land droid)
has "a lane that touched Android's own lands" "$O" "merged work/droid"
check "compiled for Android with the newest NDK's clang at the app's minSdk" \
  "$(grep -c 'lane-droid cc aarch64-linux-android24-clang ar llvm-ar' "$LANE_TEST_LOG")" 1
: > "$LANE_TEST_LOG"
O=$(out "$E/home" gate dart4)
has "a lane opened before the trunk took the crate is gated" "$O" "gated work/dart4"
check "and the trunk's crate is not taken for its own" "$(cargo_runs lane-dart4)" 0
quiet "$E/away" sync
quiet "$E/away" open line; mkdir -p "$AW/lane-surface11-line/test/fixtures"
commit "$AW/lane-surface11-line" test/fixtures/fingerprints.json "a row pinned there"
quiet "$E/away" gate line; quiet "$E/away" send line
quiet "$E/home" receive surface11/line
: > "$LANE_TEST_LOG"
O=$(out "$E/home" land surface11/line)
has "a stamped lane on an unmoved trunk is not measured again" "$O" "not measured again"
check "no gate ran" "$(gates_run)" 0
check "but the crate's tests ran here" "$(cargo_runs lane-surface11-line)" 1
has "and it lands" "$O" "merged work/surface11/line"
quiet "$E/away" sync
quiet "$E/away" open row; mkdir -p "$AW/lane-surface11-row/test/fixtures" "$AW/lane-surface11-row/packages/gpu_engine/rust"
commit "$AW/lane-surface11-row" packages/gpu_engine/rust/build.rs "a build script, which Android's compile reads too"
commit "$AW/lane-surface11-row" test/fixtures/fingerprints.json "a row this GPU disagrees with"
quiet "$E/away" gate row; quiet "$E/away" send row
quiet "$E/home" receive surface11/row
BEFORE=$(git -C "$E/home" rev-parse master)
: > "$LANE_TEST_LOG"
O=$(LANE_TEST_CARGO=red out "$E/home" land surface11/row)
has "a row this machine's GPU disagrees with refuses the stamped land" "$O" "this is refusal 8"
check "the land, holding the turn, stops at the first red (2026-12-03)" \
  "$(grep -c 'lane-surface11-row cargo test .*--no-fail-fast' "$LANE_TEST_LOG")" 1
has "every crate ran past a red one in it" "$O" "tests are red in gate — this is refusal 8"
has "and the refusal names what it left unasked" "$O" \
  "holds the turn the others wait for: aarch64-linux-android(compile) —"
check "nor was the Android check asked" \
  "$(grep -c 'lane-surface11-row cargo check' "$LANE_TEST_LOG")" 0
check "master did not move" "$(git -C "$E/home" rev-parse master)" "$BEFORE"
check "and the turn is free" "$(ls -d "$E/home/.git/lane-land.turn" 2>/dev/null | wc -l | tr -d ' ')" 0
: > "$LANE_TEST_LOG"
O=$(LANE_TEST_CARGO=red out "$E/home" crate surface11/row)
has "\`crate\`, holding no turn, runs past the red, and names the Android compile too (2026-11-24)" "$O" \
  "tests are red in gate aarch64-linux-android(compile) — this is refusal 8"
quiet "$E/home" open none; mkdir -p "$HW/lane-none/packages/gpu_engine/rust"
commit "$HW/lane-none" packages/gpu_engine/rust/n.wgsl "a kernel whose crate ran no test"
: > "$LANE_TEST_LOG"; BEFORE=$(git -C "$E/home" rev-parse master)
O=$(LANE_TEST_CARGO=empty out "$E/home" land none)
has "a crate run that passed no test is refused, though it exits 0" \
  "$O" "ran no test in gate — this is refusal 8"
check "master did not move" "$(git -C "$E/home" rev-parse master)" "$BEFORE"
# A hung crate test gives the landing turn back (관제 2026-12-15, card
# a-hung-crate-test-holds-the-landing-turn-for-everyone).
quiet "$E/home" open hang; mkdir -p "$HW/lane-hang/packages/gpu_engine/rust"
commit "$HW/lane-hang" packages/gpu_engine/rust/s.wgsl "a kernel whose test hangs"
: > "$LANE_TEST_LOG"; rm -f "$LANE_TEST_LOG.hung"; BEFORE=$(git -C "$E/home" rev-parse master)
O=$(LANE_TEST_CARGO=hang CARGO_TURN_LIMIT=3 out "$E/home" land hang)
has "a hung crate test ends at the turn's ceiling, naming the test that waited first" "$O" \
  "crate tests ran past 3 s — grid::a_stuck_test (and 1 more past 60 s)"
has "and the land is refused for it, holding the turn no longer" "$O" \
  "red in gate(ran past 3 s — grid::a_stuck_test (and 1 more past 60 s)) — this is refusal 8"
check "master did not move" "$(git -C "$E/home" rev-parse master)" "$BEFORE"
check "the landing turn is free" "$(ls -d "$E/home/.git/lane-land.turn" 2>/dev/null | wc -l | tr -d ' ')" 0
check "the shared target's turn is free" "$(ls -d "$E/home/.git/cargo-target.turn" 2>/dev/null | wc -l | tr -d ' ')" 0
check "and neither the hung cargo nor what it started runs on" \
  "$(set -- $(cat "$LANE_TEST_LOG.hung" 2>/dev/null); gone "$1" bin/cargo && gone "$2" 'sleep 300'; echo $?)" 0
check "it hung, and wrote down both" "$(wc -l < "$LANE_TEST_LOG.hung" | tr -d ' ')" 2
say "T THE SAME INPUT, GREEN HERE, IS NOT ASKED AGAIN — by a crate run, or by the land after it"
quiet "$E/home" open twice; mkdir -p "$HW/lane-twice/packages/gpu_engine/rust"
commit "$HW/lane-twice" packages/gpu_engine/rust/t.wgsl "a kernel tested before it lands"
: > "$LANE_TEST_LOG"
O=$(out "$E/home" crate twice)
check "a crate run asks this GPU, once" "$(cargo_runs lane-twice)" 1
: > "$LANE_TEST_LOG"
O=$(out "$E/home" crate twice)
check "asked again with the same input, it runs none" "$(cargo_runs lane-twice)" 0
has "and says when it was green" "$O" "gate green here with the same input ("
has "and for Android" "$O" "compiled for aarch64-linux-android here with the same input ("
check "nor builds the module only the tests open" "$(grep -c 'lane-twice cargo build' "$LANE_TEST_LOG")" 0
commit "$E/home" moved.txt "the trunk moves on, with no Rust"
: > "$LANE_TEST_LOG"
O=$(out "$E/home" land twice)
has "its land, rebased onto that trunk, lands" "$O" "merged work/twice"
check "and runs the crate's tests no more" "$(cargo_runs lane-twice)" 0
quiet "$E/home" open half; mkdir -p "$HW/lane-half/packages/gpu_engine/rust"
commit "$HW/lane-half" packages/gpu_engine/rust/h.wgsl "a kernel the gate disagrees with"
: > "$LANE_TEST_LOG"
O=$(LANE_TEST_CARGO=redgate out "$E/home" crate half)
has "a crate run red is refused" "$O" "tests are red in gate — this is refusal 8"
: > "$LANE_TEST_LOG"
O=$(out "$E/home" crate half)
has "asked again, the Android green answers for itself" "$O" "compiled for aarch64-linux-android here with the same input ("
check "and the red is asked again" "$(cargo_runs lane-half)" 1
check "and what the red said is still there, under a name no run reuses" \
  "$(cat "$HW"/lane-half/build/lane-crate-gate-red-*.log 2>/dev/null | grep -c FAILED)" 1
commit "$HW/lane-half" packages/gpu_engine/rust/h2.wgsl "one more line of Rust"
: > "$LANE_TEST_LOG"
O=$(out "$E/home" crate half)
check "a line of Rust more is asked again" "$(cargo_runs lane-half)" 1
mkdir -p "$HW/lane-half/test/fixtures"
commit "$HW/lane-half" test/fixtures/clusters.json "a fixture the crate's tests read"
: > "$LANE_TEST_LOG"
O=$(out "$E/home" crate half)
check "and so is a file they read outside the crate" "$(cargo_runs lane-half)" 1
commit "$HW/lane-half" packages/gpu_engine/rust/h3.wgsl "a kernel never asked of this GPU"
echo "an edit nobody committed" >> "$HW/lane-half/packages/gpu_engine/rust/h3.wgsl"
quiet "$E/home" crate half
git -C "$HW/lane-half" checkout -q -- packages/gpu_engine/rust/h3.wgsl
: > "$LANE_TEST_LOG"
O=$(out "$E/home" crate half)
check "a run of an edit nobody committed answers for no commit" "$(cargo_runs lane-half)" 1
quiet "$E/home" drop half
quiet "$E/home" open reads; mkdir -p "$HW/lane-reads/lib/src/native"
commit "$HW/lane-reads" lib/src/native/qa_tablet_bridge.dart "a Dart file the crate's tests read"
: > "$LANE_TEST_LOG"
O=$(out "$E/home" land reads)
has "a lane that changed only a file the crate's tests read lands" "$O" "merged work/reads"
check "and pays for them — one list says what they answer to" \
  "$(cargo_runs lane-reads)" 1
say "T2 THE LANDING'S OWN PLACE: a land builds there from one path, and what it leaves for after it — plain release, Android — is asked of a commit there"
: > "$LANE_TEST_LOG"
O=$(out "$E/home" engine release)
has "a machine that names no place for it is told where to write one" "$O" "landing_place."
check "and no cargo ran" "$(grep -c 'cargo ' "$LANE_TEST_LOG")" 0
PLACE="$E/place"; mkdir -p "$E/cache/anicel"; echo "$PLACE" > "$E/cache/anicel/landing_place"
TIP=$(git -C "$E/home" rev-parse master)
O=$(out "$E/home" engine release)
has "the trunk's tests run in plain release" "$O" "release green (2 passed)"
check "alone, in the place's own checkout" \
  "$(grep -c '^checkout cargo test .*--release' "$LANE_TEST_LOG") $(grep -c 'cargo ' "$LANE_TEST_LOG")" "1 1"
check "which stands at the trunk's commit" "$(git -C "$PLACE/release/checkout" rev-parse HEAD)" "$TIP"
has "the green names the commit it was seen at" "$(tail -n 1 "$E/cache/anicel/crate_greens.tsv")" "$TIP"
: > "$LANE_TEST_LOG"
O=$(out "$E/home" engine release)
has "asked again with the same input, it runs none" "$O" "release green here with the same input ("
check "no cargo" "$(grep -c 'cargo ' "$LANE_TEST_LOG")" 0
quiet "$E/home" engine android
check "Android's compile is asked there too, and no test" \
  "$(grep -c '^checkout cargo check .*aarch64' "$LANE_TEST_LOG") $(grep -c 'cargo test' "$LANE_TEST_LOG")" "1 0"
O=$(out "$E/home" engine debug)
has "and nothing else is" "$O" "engine takes release or android"
quiet "$E/home" open placed; mkdir -p "$HW/lane-placed/packages/gpu_engine/rust"
commit "$HW/lane-placed" packages/gpu_engine/rust/p.rs "a line of Rust"
: > "$LANE_TEST_LOG"; rm -f "$E/cache/anicel/landings.tsv"
O=$(out "$E/home" land placed)
has "a land on a machine with a place lands" "$O" "merged work/placed"
check "its tests ran in the place, and nowhere else" \
  "$(grep -c '^checkout cargo test' "$LANE_TEST_LOG") $(cargo_runs lane-placed)" "1 0"
check "on the commit it merged" "$(git -C "$PLACE/gate/checkout" rev-parse HEAD)" \
  "$(git -C "$E/home" rev-parse master)"
has "why it asked is said: what changed since the last green" "$O" "gate was last green at"
has "by name" "$O" "packages/gpu_engine/rust/p.rs"
TOLD="$(cat "$E/cache/anicel/landings.tsv" 2>/dev/null)"
check "a landing leaves one line" "$(printf '%s\n' "$TOLD" | wc -l | tr -d ' ')" 1
has "which names it" "$TOLD" "$(printf '%s\tplaced\tcommits=1 engine=yes firm=' "$(git -C "$E/home" rev-parse master | cut -c1-10)")"
for word in waited analyze tests apple engine engine_build took; do
  has "and how long it took: $word" "$TOLD" " $word="
done
has "and how many tests it asked" "$TOLD" " asked="
quiet "$E/home" open many1; commit "$HW/lane-many1" many1.txt 1
O=$(LANE_TEST_NEAR=2000 LANE_TEST_PAST="assets/fonts/a.ttf pubspec.yaml" out "$E/home" land many1)
TOLD="$(tail -n 1 "$E/cache/anicel/landings.tsv")"
MOST="$(sed -n 's/.* asked=\([0-9]*\).*/\1/p' <<<"$TOLD")"
check "🚨two thousand near tests are asked, and none left to another check" \
  "$([ "${MOST:-0}" -ge 2000 ] && echo all)" all
has "what every test reads is named as it lands" "$O" "asked of their own readers alone: assets/fonts/a.ttf pubspec.yaml"
has "and in its line" "$TOLD" " readers_alone=assets/fonts/a.ttf,pubspec.yaml"
quiet "$E/home" open unchosen; commit "$HW/lane-unchosen" unchosen.txt 1
O=$(LANE_TEST_UNCHOSEN="the graph broke" out "$E/home" land unchosen)
has "🚨where its tests cannot be chosen nothing lands" "$O" "could not be chosen: the graph broke"
check "and its lane stands" "$(went unchosen)" stands
quiet "$E/home" open placed2; mkdir -p "$HW/lane-placed2/packages/gpu_engine/rust"
commit "$HW/lane-placed2" packages/gpu_engine/rust/q.rs "a line of Rust by hand"
echo "left by a run" > "$PLACE/gate/checkout/a.txt"
: > "$LANE_TEST_LOG"
O=$(out "$E/home" crate placed2)
check "a lane's own run stays in the lane's turn, out of the place" \
  "$(grep -c '^checkout cargo test' "$LANE_TEST_LOG") $(cargo_runs lane-placed2)" "0 1"
O=$(out "$E/home" land placed2)
has "and its green answers its land" "$O" "gate green here with the same input ("
quiet "$E/home" open counted; mkdir -p "$HW/lane-counted/packages/gpu_engine/rust"
commit "$HW/lane-counted" packages/gpu_engine/rust/r.rs "one more line"
git -C "$HW/lane-counted" revert --no-edit HEAD >/dev/null 2>&1
sed -i 's/^[0-9a-f]* gate\t/0000 gate\t/' "$E/cache/anicel/crate_greens.tsv"
O=$(out "$E/home" crate counted)
has "🚨greens that stop answering though nothing changed are said to" "$O" "NOTHING its tests read"
rm -f "$E/cache/anicel/landing_place"; git -C "$E/home" worktree prune
quiet "$E/home" drop counted
say "T4 EVERY PLATFORM'S OWN: Apple's asks for a Mac's green on the same files, and Linux's is the PR's"
git init -q --bare "$E/origin.git"; git -C "$E/home" remote add origin "$E/origin.git"
quiet "$E/home" open mac; mkdir -p "$HW/lane-mac/macos"; commit "$HW/lane-mac" macos/Runner.swift "a window of the Mac's"
BEFORE=$(git -C "$E/home" rev-parse master)
O=$(out "$E/home" land mac)
has "a lane that touched the Mac's own, seen by no Mac, is refused" "$O" "this is refusal 10"
check "master did not move" "$(git -C "$E/home" rev-parse master)" "$BEFORE"
SEEN=$(git -C "$HW/lane-mac" rev-parse HEAD)
git -C "$E/home" push -q origin "$SEEN:refs/apple-tests/$(git -C "$E/home" rev-parse "$SEEN^{tree}")"
commit "$E/home" past.txt "the trunk moves on past what the Mac saw"
O=$(out "$E/home" land mac)
has "green on a Mac as it stood, it lands rebased" "$O" "merged work/mac"
quiet "$E/home" open mac2; commit "$HW/lane-mac2" macos/Runner.swift "another window"
O=$(out "$E/home" land mac2)
has "refused, it says what the nearest green lacks" "$O" \
  "the nearest a Mac was green on is another in 1 file(s) — $(git -C "$E/home" rev-parse --short "$SEEN")"
has "by name" "$(grep 'the nearest a Mac' <<<"$O")" "macos/Runner.swift"
O=$(LANE_APPLE_LATER="the Mac is away tonight" out "$E/home" land mac2)
has "or for a reason, which it says" "$O" "no Mac has seen it — the Mac is away tonight"
quiet "$E/home" open mac3; commit "$HW/lane-mac3" macos/Runner.swift "a third window"
git -C "$HW/lane-mac3" rev-parse HEAD > "$E/mac-told"
commit "$E/home" past3.txt "and on once more"
O=$(ANICEL_BOARD=the-board LANE_TEST_MAC="$E/mac-told" out "$E/home" land mac3)
has "green by the Mac's own word on the board, with no name pushed for it" "$O" "merged work/mac3"
quiet "$E/home" open lin; mkdir -p "$HW/lane-lin/linux"; commit "$HW/lane-lin" linux/main.cc "Linux's own"
O=$(out "$E/home" land lin)
has "Linux's is said to be the PR's, and lands" "$O" "the PR's jobs do"
has "it lands" "$O" "merged work/lin"
git -C "$E/home" remote remove origin
say "T5 A FIRM LANE LANDS BY ITSELF — what is firm goes at once, what becomes firm meanwhile goes next"
quiet "$E/home" open done1; commit "$HW/lane-done1" d1.txt 1
O=$(out "$E/home" firm done1 "its own tests, and the two that name it")
has "said to be firm where nobody lands, it lands" "$O" "merged work/done1"
has "and what landed is run wide by itself" "$O" "what landed is run wide by itself"
has "its log says after whose landing, and how to end it" "$(cat "$E/cache/anicel/wide_check.log")" "bash tool/lane.sh wide stop"
# One that runs is ended by its name, and a stranger given its number is not.
mkdir -p "$E/cache/anicel"
bash -c 'sleep 300; : master_check' & W1=$!
echo "$W1" > "$E/cache/anicel/wide_check.pid"
quiet "$E/home" wide stop; sleep 1
check "wide stop ends the one that runs" "$(kill -0 "$W1" 2>/dev/null && echo runs || echo gone)" gone
bash -c 'sleep 300; : a stranger' & W2=$!
echo "$W2" > "$E/cache/anicel/wide_check.pid"
quiet "$E/home" wide stop; sleep 1
check "⛔and nobody who was given its number since" "$(kill -0 "$W2" 2>/dev/null && echo runs || echo gone)" runs
kill "$W2" 2>/dev/null; rm -f "$E/cache/anicel/wide_check.pid"
quiet "$E/home" wide hold "tomorrow, by three machines"
has "held, landings begin none, and why is said" "$(out "$E/home" wide)" "begin none — "
O=$(bash -c 'cd "$1" && . <(sed -n "/^check_what_landed() {/,/^}/p" tool/lane.sh) && MACHINE_FOLDER="$2" check_what_landed a-lane' _ "$E/home" "$E/cache/anicel")
has "nor does the next" "$O" "is not run wide"
quiet "$E/home" wide free
check "its worktree went, and it is out of the line" "$(went done1) $(ls "$E/home/.git/lane-firm" | wc -l | tr -d ' ')" "gone 0"
quiet "$E/home" open held1; commit "$HW/lane-held1" h1.txt 1
quiet "$E/home" open held2; commit "$HW/lane-held2" h2.txt 2
quiet "$E/home" open rust1; mkdir -p "$HW/lane-rust1/packages/gpu_engine/rust"; commit "$HW/lane-rust1" packages/gpu_engine/rust/f1.rs "fn f() {}"
O=$(LANE_TEST_FLUTTER=red out "$E/home" firm held1)
has "🚨one the analyzer has a word on is not firm" "$O" "work/held1 is not firm: analyze is not clean"
check "and never stands in the line" "$(ls "$E/home/.git/lane-firm" | wc -l | tr -d ' ') $(went held1)" "0 stands"
O=$(LANE_TEST_DECIDES=itself out "$E/home" firm held1)
has "🚨nor is one that decides what the user was not asked" "$O" "work/held1 does not go in yet"
O=$(LANE_TEST_DECIDES=itself out "$E/home" land held1)
has "and no land takes it" "$O" "work/held1 does not go in yet"
check "and it stands as it did" "$(ls "$E/home/.git/lane-firm" | wc -l | tr -d ' ') $(went held1)" "0 stands"
: > "$LANE_TEST_LOG"
O=$(cd "$HW/lane-held1" && bash "$E/home/tool/lane.sh" analyze 2>&1)
check "its owner asks it where it stands, near what changed alone, and its green is kept" \
  "$(grep -c 'lane-held1 dart analyze --fatal-infos lib/near.dart' "$LANE_TEST_LOG") $(grep -c 'lane-held1 flutter analyze' "$LANE_TEST_LOG")" "1 0"
mkdir -p "$E/home/.git/lane-firm.turn"; echo "$$" > "$E/home/.git/lane-firm.turn/pid"
O=$(out "$E/home" firm held1)
has "so firm asks no more" "$O" "analyze was clean on this very tree — not run again"
check "and it ran once" "$(grep -c 'lane-held1 dart analyze' "$LANE_TEST_LOG")" 1
has "where the line is being landed it is taken next, and this ends" "$O" "it takes this one next"
check "nothing landed of it" "$(went held1)" stands
check "and nothing is run wide for it" "$(grep -c "run wide" <<<"$O")" 0
quiet "$E/home" firm rust1; quiet "$E/home" firm held2 "a word"
O=$(out "$E/home" firm)
has "the line says who stands, in the order they were firm" "$(tr '\n' ' ' <<<"$O")" "held1"
has "and what was run" "$O" "a word"
rm -rf "$E/home/.git/lane-firm.turn"
quiet "$E/home" open last1; commit "$HW/lane-last1" l1.txt 1
: > "$LANE_TEST_LOG"
O=$(out "$E/home" firm last1)
has "the app's go together" "$O" "firm — held1 held2 last1"
has "the engine's apart, after them" "$O" "firm — rust1"
check "and every one landed, by two lands" \
  "$(went held1) $(went held2) $(went last1) $(went rust1) $(grep -o 'lane: firm — ' <<<"$O" | wc -l | tr -d ' ')" "gone gone gone gone 2"
check "the engine's tests were asked once" "$(grep -c 'cargo test' "$LANE_TEST_LOG")" 1
quiet "$E/home" open every1; commit "$HW/lane-every1" e1.txt 1
: > "$LANE_TEST_LOG"
O=$(cd "$HW/lane-every1" && LANE_TEST_READERS=whole bash "$E/home/tool/lane.sh" analyze 2>&1)
check "where everything is to be read, the whole is asked" \
  "$(grep -c 'lane-every1 flutter analyze' "$LANE_TEST_LOG") $(grep -c 'lane-every1 dart analyze' "$LANE_TEST_LOG")" "1 0"
commit "$HW/lane-every1" e1.txt 2; : > "$LANE_TEST_LOG"
quiet "$E/home" firm every1
check "🚨a near green is none for the land: it asks the whole" \
  "$(grep -c 'lane-every1 dart analyze' "$LANE_TEST_LOG") $(grep -c 'lane-every1 flutter analyze' "$LANE_TEST_LOG") $(went every1)" "1 1 gone"
quiet "$E/home" open big1; commit "$HW/lane-big1" g1.txt 1
quiet "$E/home" open little1; commit "$HW/lane-little1" g2.txt 1
quiet "$E/home" open little2; commit "$HW/lane-little2" g3.txt 1
mkdir -p "$E/home/.git/lane-firm.turn"; echo "$$" > "$E/home/.git/lane-firm.turn/pid"
LANE_TEST_NEAR=450 quiet "$E/home" firm big1; LANE_TEST_NEAR=30 quiet "$E/home" firm little1
check "how many tests its gate asks is written as a lane is called firm" \
  "$(sed -n 4p "$E/home/.git/lane-firm/big1") $(sed -n 4p "$E/home/.git/lane-firm/little1")" "450 30"
rm -rf "$E/home/.git/lane-firm.turn"
O=$(out "$E/home" firm little2)
check "🚨the small go first, together, and the large after them" \
  "$(firms)" "little1 little2|big1|"
check "and all three landed" "$(went big1) $(went little1) $(went little2)" "gone gone gone"
quiet "$E/home" open big2; commit "$HW/lane-big2" g4.txt 1
quiet "$E/home" open little3; commit "$HW/lane-little3" g5.txt 1
mkdir -p "$E/home/.git/lane-firm.turn"; echo "$$" > "$E/home/.git/lane-firm.turn/pid"
LANE_TEST_NEAR=450 quiet "$E/home" firm big2
rm -rf "$E/home/.git/lane-firm.turn"
O=$(LANE_LARGE_WAITS=0 out "$E/home" firm little3)
check "one that has waited its hour goes before the small, and alone" \
  "$(firms)" "big2|little3|"
quiet "$E/home" open bad1; commit "$HW/lane-bad1" b1.txt 1
quiet "$E/home" open mac1; mkdir -p "$HW/lane-mac1/ios"; commit "$HW/lane-mac1" ios/m1.swift "let a = 1"
O=$(out "$E/home" firm mac1)
has "one that waits for the Mac keeps its place" "$O" "work/mac1 waits in the line for the Mac"
check "and it is in the line yet, not landed" "$(went mac1) $(ls "$E/home/.git/lane-firm" | wc -l | tr -d ' ')" "stands 1"
quiet "$E/home" open app1; commit "$HW/lane-app1" a1.txt 1
quiet "$E/home" firm app1
check "and the rest goes without it" "$(went app1) $(went mac1)" "gone stands"
git -C "$E/home" update-ref refs/apple-tests/seen "$(git -C "$E/home" rev-parse work/mac1)"
quiet "$E/home" firm mac1
check "the Mac green on it, it lands" "$(went mac1) $(ls "$E/home/.git/lane-firm" | wc -l | tr -d ' ')" "gone 0"
quiet "$E/home" open mac4; mkdir -p "$HW/lane-mac4/ios"; commit "$HW/lane-mac4" ios/m4.swift "let b = 1"
rm -f "$E/mac-told" "$LANE_TEST_LOG.board"
for _ in 1 2; do (cd "$HW/lane-mac4" && ANICEL_BOARD=the-board bash "$E/home/tool/lane.sh" analyze >/dev/null 2>&1); done
has "관제 is told a lane needs the Mac as it is analyzed, with what changed" "$(cat "$LANE_TEST_LOG.board")" \
  "work/mac4** @$(git -C "$HW/lane-mac4" rev-parse HEAD)"
has "by its files" "$(cat "$LANE_TEST_LOG.board")" "ios/m4.swift"
check "once a commit" "$(wc -l < "$LANE_TEST_LOG.board" | tr -d ' ')" 1
commit "$HW/lane-mac4" ios/m4b.swift "let c = 1"
(cd "$HW/lane-mac4" && ANICEL_BOARD=the-board bash "$E/home/tool/lane.sh" analyze >/dev/null 2>&1)
check "and again for another" "$(wc -l < "$LANE_TEST_LOG.board" | tr -d ' ')" 2
(cd "$E/home" && ANICEL_BOARD=the-board LANE_TEST_MAC="$E/mac-told" LANE_MAC_ROUNDS=60 LANE_MAC_NAP=1 \
  bash tool/lane.sh firm mac4 >"$E/mac4.out" 2>&1) & MAC4=$!
for _ in $(seq 150); do grep -q "is asked for each minute" "$E/mac4.out" && break; sleep 0.2; done
check "one firm with no Mac's answer waits, and holds no turn" \
  "$(went mac4) $([ -d "$E/home/.git/lane-firm.turn" ] && echo held || echo free)" "stands free"
git -C "$HW/lane-mac4" rev-parse HEAD > "$E/mac-told"
wait "$MAC4"
check "and lands by itself as the answer comes" "$(went mac4)" "gone"
quiet "$E/home" open next1; commit "$HW/lane-next1" n1.txt 1
for t in lane-firm.turn lane-land.turn; do mkdir -p "$E/home/.git/$t"; echo "$$" > "$E/home/.git/$t/pid"; done
printf '%s\n' "$(git -C "$E/home" rev-parse master)" on-its-way > "$E/home/.git/lane-land.turn/tip"
: > "$LANE_TEST_LOG"; : > "$LANE_TEST_LOG.affected"
O=$(out "$E/home" firm next1)
has "while another lands, what goes next is measured as it would land" "$O" "what goes next is green as it would land"
check "near what changed as it was called firm, whole and tested in a checkout of its own" \
  "$(grep -c '^lane-next1 dart analyze' "$LANE_TEST_LOG") $(grep -c '^next-in-line .*flutter analyze' "$LANE_TEST_LOG") $(grep -c '^next-in-line .*--files-from' "$LANE_TEST_LOG.affected")" "1 1 1"
check "and nothing of it landed" "$(went next1)" stands
rm -rf "$E/home/.git/lane-firm.turn" "$E/home/.git/lane-land.turn"
: > "$LANE_TEST_LOG"
O=$(out "$E/home" firm next1)
has "its own land finds the same tree" "$O" "analyze was clean on this very tree — not run again"
check "analyzes nothing, and lands it" "$(grep -c 'flutter analyze' "$LANE_TEST_LOG") $(went next1)" "0 gone"
# Who lands the line stands in the land's line first: what goes next is
# measured beside, and no longer than the land before it lasts.
quiet "$E/home" open next3; commit "$HW/lane-next3" n3.txt 1
T="$E/home/.git/lane-land.turn"; mkdir -p "$T"; echo "$$" > "$T/pid"
printf '%s\n' "$(git -C "$E/home" rev-parse master)" on-its-way > "$T/tip"
: > "$LANE_TEST_LOG.affected"
(cd "$E/home" && LANE_TEST_AFFECTED=slow bash tool/lane.sh firm next3 >"$E/next3.out" 2>&1) & NEXT3=$!
for _ in $(seq 300); do
  grep -q '^next-in-line .*--files-from' "$LANE_TEST_LOG.affected" && grep -qs next3 "$T.line"/* && break
  sleep 0.2
done
check "🚨one firm stands in the land's line while what goes next is measured" \
  "$(grep -qs next3 "$T.line"/* && echo stands) $(grep -c '^next-in-line .*--files-from' "$LANE_TEST_LOG.affected")" "stands 1"
rm -rf "$T"
wait "$NEXT3"
check "and lands as that land is over" "$(went next3)" gone
for _ in $(seq 100); do grep -q "measured no further" "$E/next3.out" && break; sleep 0.2; done
has "whose measuring ends with it" "$(cat "$E/next3.out")" "measured no further — the land before it is over"
O=$(LANE_TEST_FLUTTER=red_arch out "$E/home" firm bad1)
has "🚨a lane that went red leaves the line, and is named" "$O" "work/bad1 went down"
check "its worktree stands, and the line is empty" "$(went bad1) $(ls "$E/home/.git/lane-firm" | wc -l | tr -d ' ')" "stands 0"
mkdir -p "$E/home/.git/lane-firm.turn"; echo "$$" > "$E/home/.git/lane-firm.turn/pid"
quiet "$E/home" firm bad1; commit "$HW/lane-bad1" b1.txt 2
O=$(out "$E/home" firm)
has "one written in after it was firm is not" "$O" "was written in after it was firm"
check "and is out of the line" "$(ls "$E/home/.git/lane-firm" | wc -l | tr -d ' ')" 0
quiet "$E/home" firm bad1; quiet "$E/home" unfirm bad1
check "unfirm takes one out" "$(ls "$E/home/.git/lane-firm" | wc -l | tr -d ' ')" 0
echo edit > "$HW/lane-bad1/b1.txt"
O=$(out "$E/home" firm bad1)
has "one with an edit nobody committed is not firm" "$O" "uncommitted changes"
rm -rf "$E/home/.git/lane-firm.turn"; git -C "$HW/lane-bad1" checkout -q -- .; quiet "$E/home" drop bad1
# A lane its land moved is firm where it was moved to. Open before the
# trunk moves, so that its land lays it anew.
quiet "$E/home" open seen1; commit "$HW/lane-seen1" s1.txt 1
quiet "$E/home" open past1; commit "$HW/lane-past1" p1.txt 1; quiet "$E/home" firm past1
(cd "$HW/lane-seen1" && bash "$E/home/tool/lane.sh" analyze >/dev/null 2>&1)
WAS=$(git -C "$E/home" rev-parse work/seen1)
(cd "$E/home" && LANE_TEST_SLOW=25 bash tool/lane.sh firm seen1 >"$E/seen.out" 2>&1) & SEEN=$!
for _ in $(seq 300); do grep -qx seen1 "$E/home/.git/lane-land.turn/tip" 2>/dev/null && break; sleep 0.2; done
check "its land laid it on another end" "$([ "$(git -C "$E/home" rev-parse work/seen1)" != "$WAS" ] && echo moved)" moved
O=$(out "$E/home" firm)
has "a lane that is landing is still in the line for who looks" "$O" "seen1"
check "and is not said to be written in" "$(grep -c 'written in' <<<"$O") $(ls "$E/home/.git/lane-firm" | wc -l | tr -d ' ')" "0 1"
wait "$SEEN"
check "and lands, and is out of it" "$(went seen1) $(ls "$E/home/.git/lane-firm" | wc -l | tr -d ' ')" "gone 0"
say "T6 THE ENGINE'S TESTS ARE ASKED BEFORE THE TURN: their lane waits for them as for the Mac, and holds up nobody"
echo "$E/ahead" > "$E/cache/anicel/landing_place"
rusty() { quiet "$E/home" open "$1"; mkdir -p "$HW/lane-$1/packages/gpu_engine/rust"; commit "$HW/lane-$1" "packages/gpu_engine/rust/$2" "what $1 does"; }
waiting() { (cd "$E/home" && LANE_MAC_ROUNDS=90 LANE_MAC_NAP=1 bash tool/lane.sh "$@" 2>&1 | tr '\n' ' '); }
# Till the run that asks the engine's tests ahead has ended.
asked_ahead() { local _; for _ in $(seq 300); do [ -d "$E/home/.git/lane-firm.engine" ] || return 0; sleep 0.2; done; }
rusty eng1 e1.rs; : > "$LANE_TEST_LOG"; : > "$LANE_TEST_LOG.turn"
O=$(waiting firm eng1)
has "it waits in the line for them" "$O" "work/eng1 waits in the line for the engine's tests"
has "they are run on what it would leave" "$O" "the engine's tests are green as it would land — eng1"
has "and it lands by itself, its land finding them green" "$O" "gate green here with the same input ("
check "asked once, with no land's turn held" \
  "$(went eng1) $(grep -c 'cargo test' "$LANE_TEST_LOG") $(tr '\n' ' ' < "$LANE_TEST_LOG.turn")" "gone 1 out "
rusty eng2 e2.rs; quiet "$E/home" open app2; commit "$HW/lane-app2" a2.txt 2
mkdir -p "$E/home/.git/lane-firm.turn"; echo "$$" > "$E/home/.git/lane-firm.turn/pid"
for l in eng2 app2; do LANE_TEST_FREE=100 quiet "$E/home" firm "$l"; done; rm -rf "$E/home/.git/lane-firm.turn"
# No memory for them: the line goes on without them, and keeps the lane.
asked_ahead; quiet "$E/home" open app3; commit "$HW/lane-app3" a3.txt 3
O=$(LANE_TEST_FREE=100 out "$E/home" firm app3)
has "the app's go past the one firm before them" "$O" "firm — app2 app3"
has "with no memory for the engine's tests they are not begun" "$O" "the engine's tests wait for memory"
check "and their lane keeps its place" "$(went app2) $(went app3) $(went eng2) $(ls "$E/home/.git/lane-firm")" "gone gone stands eng2"
rusty eng3 breaks.rs; rusty eng4 e4.rs
mkdir -p "$E/home/.git/lane-firm.turn"; echo "$$" > "$E/home/.git/lane-firm.turn/pid"
quiet "$E/home" unfirm eng2
for l in eng3 eng2; do LANE_TEST_FREE=100 quiet "$E/home" firm "$l"; done; rm -rf "$E/home/.git/lane-firm.turn"
: > "$LANE_TEST_LOG.turn"
O=$(LANE_TEST_CARGO=red_with waiting firm eng4)
has "🚨red together, the first is asked alone" "$O" "asked again of eng3 alone"
has "and goes down for its own red, named" "$O" "work/eng3 went down — the engine's tests are red"
check "the others land, and nobody held the turn for any of it" \
  "$(went eng3) $(went eng2) $(went eng4) $(sort -u "$LANE_TEST_LOG.turn" | tr '\n' ' ')$(ls "$E/home/.git/lane-firm" | wc -l | tr -d ' ')" "stands gone gone out 0"
rusty eng6 e6.rs; asked_ahead; echo 9000 > "$LANE_TEST_LOG.free"
(CARGO_GIVES_WAY_LOOK=1 LANE_TEST_CARGO=hang waiting firm eng6 > "$E/eng6.out") & ENG6=$!
for _ in $(seq 900); do [ -s "$LANE_TEST_LOG.hung" ] && break; sleep 0.2; done
echo 100 > "$LANE_TEST_LOG.free"
for _ in $(seq 900); do [ -s "$E/cache/anicel/engine_gave_way.tsv" ] && break; sleep 0.2; done
has "🚨the memory wanted elsewhere, they give way, and it is written down" \
  "$(cat "$E/cache/anicel/engine_gave_way.tsv" 2>/dev/null)" "100 MB of memory left"
check "with what they had started" "$(gone "$(tail -n 1 "$LANE_TEST_LOG.hung")" sleep && echo gone)" gone
quiet "$E/home" unfirm eng6; wait "$ENG6"
check "the lane keeps its place till then, told of no red" \
  "$(went eng6) $(grep -c 'went down' "$E/eng6.out")" "stands 0"
rm -f "$LANE_TEST_LOG.free" "$LANE_TEST_LOG.hung"
mkdir -p "$E/cache/anicel/test_queue"; printf '%s\ta game\n' "$(( $(date +%s) + 900 ))" > "$E/cache/anicel/test_queue/window"
asked_ahead; O=$(out "$E/home" firm eng6)
has "nor do they begin while the machine's window is open" "$O" "the engine's tests wait — "
rm -f "$E/cache/anicel/test_queue/window"; quiet "$E/home" unfirm eng6; quiet "$E/home" drop eng6
rusty eng5 e5.rs
O=$(LANE_TEST_CARGO=empty waiting firm eng5)
has "come to no answer, they are the land's to ask, as they were" "$O" "came to no answer before the turn"
has "which refuses it" "$O" "ran no test in gate"
check "and it is not landed" "$(went eng5)" stands
for l in eng3 eng5; do quiet "$E/home" drop "$l"; done; rm -f "$E/cache/anicel/landing_place"; git -C "$E/home" worktree prune
say "T7 THE TRUNK'S OWN RED HOLDS NO LANE: a red test is asked of the trunk, and only one red there in the same words is the trunk's"
echo "$E/place7" > "$E/cache/anicel/landing_place"; unset ANICEL_BOARD
A7='test/a_test.dart\tthe envelope — Expected: <0> Actual: <318>\n' B7='test/a_test.dart\tthe sheet — Expected: <0> Actual: <404>\n'
trunk7() { quiet "$E/home" open "$1"; commit "$HW/lane-$1" "$1.txt" "$1"; }
trunk7 red1; WAS7="$(git -C "$E/home" rev-parse master)"; rm -f "$LANE_TEST_LOG.board"
O=$(ANICEL_BOARD=here LANE_TEST_WORDS="$A7" LANE_TEST_TRUNK_WORDS="$A7" out "$E/home" land red1)
has "red in the trunk's words alone, it lands" "$O" "merged work/red1"
has "and is told whose the red is" "$O" "master is red by itself, in the same words — not work/red1's"
check "🚨the trunk was asked as it stood before the lane" "$(cat "$LANE_TEST_LOG.trunk")" "$WAS7"
has "and the board is told of it, to the control tower" "$(cat "$LANE_TEST_LOG.board" 2>/dev/null)" '"to":"관제","note":"🔴'
check "in a line any reader takes" "$(node -e 'const fs=require("fs");console.log(JSON.parse(fs.readFileSync(0,"utf8")).note.includes("<318>"))' < "$LANE_TEST_LOG.board" 2>&1)" true
trunk7 red2
O=$(ANICEL_BOARD=here LANE_TEST_WORDS="$A7$B7" LANE_TEST_TRUNK_WORDS="$A7" out "$E/home" land red2)
has "🚨a second red of the same file is the lane's" "$O" "the architecture gate is red"
has "and is named, apart from the trunk's" "$O" "not the trunk's: test/a_test.dart"
check "the board hears the same red once" "$(wc -l < "$LANE_TEST_LOG.board" | tr -d ' ')" 1
O=$(LANE_TEST_WORDS="$B7" LANE_TEST_TRUNK_WORDS="${B7/404/318}" out "$E/home" land red2)
has "🚨the same test with another number is the lane's" "$O" "the architecture gate is red"
O=$(LANE_TEST_WORDS="$A7" out "$E/home" land red2)
has "green on the trunk, it is the lane's" "$O" "the architecture gate is red"
T7N="$(wc -l < "$LANE_TEST_LOG.trunk")"
O=$(LANE_TEST_TRUNK_GREEN=1 LANE_TEST_WORDS="$A7" LANE_TEST_TRUNK_WORDS="$A7" out "$E/home" land red2)
has "known green on the trunk, it is the lane's at once" "$O" "master was green in test/a_test.dart"
check "and no checkout of the trunk is asked" "$(wc -l < "$LANE_TEST_LOG.trunk")" "$T7N"
O=$(LANE_TEST_WORDS='test/a_test.dart\t\n' LANE_TEST_TRUNK_WORDS='test/a_test.dart\t\n' out "$E/home" land red2)
has "and so is a red that gives no reason" "$O" "the architecture gate is red"
rm -f "$E/cache/anicel/landing_place"
O=$(LANE_TEST_WORDS="$A7" LANE_TEST_TRUNK_WORDS="$A7" out "$E/home" land red2)
has "and any, where no landing's place is named" "$O" "the architecture gate is red"
quiet "$E/home" drop red2; git -C "$E/home" worktree prune

say "T8 WHAT GOT BETTER IS LOWERED, NOT REFUSED: the ratchet's file is mended on the lane, asked again, and lands with it"
mkdir -p "$E/home/test"; commit "$E/home" test/t8_test.dart "a ceiling of the trunk"
low8() { quiet "$E/home" open "$1"; commit "$HW/lane-$1" "$1.txt" "$1"; }
R8='test/t8_test.dart\tthe count — lower the ceiling\n'
low8 low1
O=$(LANE_TEST_RED_WHERE=unlowered LANE_TEST_WORDS="$R8" LANE_TEST_LOWERS=test/t8_test.dart out "$E/home" land low1)
has "a lane that got better lands" "$O" "merged work/low1"
has "and is told what was lowered on it" "$O" "are lowered on work/low1 — test/t8_test.dart"
check "in a commit of its own, over the lane's" "$(git -C "$E/home" log -2 --format=%s master | tr '\n' '|')" \
  "Lower what got better in the ratchets|low1|"
low8 low2; low8 low3; git -C "$E/home" checkout -q master; commit "$E/home" test/t8_test.dart "a ceiling again"
O=$(LANE_TEST_RED_WHERE=unlowered LANE_TEST_WORDS="$R8" LANE_TEST_LOWERS=test/t8_test.dart out "$E/home" land low2 low3)
has "and so does a bundle, its gates run once" "$O" "merged low2 low3"
check "with the one commit more" "$(git -C "$E/home" log -3 --format=%s master | tr '\n' '|')" \
  "Lower what got better in the ratchets|low3|low2|"
low8 low4; BEFORE8="$(git -C "$HW/lane-low4" rev-parse HEAD)"
O=$(LANE_TEST_WORDS="$R8" LANE_TEST_LOWERS=test/t8_test.dart out "$E/home" land low4)
has "🚨still red with it lowered, it is refused" "$O" "the architecture gate is red"
check "and nothing of it is left in the lane" \
  "$(git -C "$HW/lane-low4" rev-parse HEAD) $(git -C "$HW/lane-low4" status --short | wc -l | tr -d ' ')" "$BEFORE8 0"
quiet "$E/home" drop low4

say "T3 A WHOLE RUN HAS A REASON, AND A BUNDLE LEAVES SMALL"
quiet "$E/home" open whole; mkdir -p "$HW/lane-whole/packages/gpu_engine/rust"
commit "$HW/lane-whole" packages/gpu_engine/rust/w.rs "a lane that would ask them all"
: > "$LANE_TEST_LOG"
O=$(unset ANICEL_WHOLE; out "$E/home" crate whole)
has "the engine's whole tests, asked from a lane, are refused" "$O" "ANICEL_WHOLE="
has "with the value of a refusal" "$O" "[exit 2]"
O="$O$(ANICEL_WHOLE=x out "$E/home" crate whole)"
check "nor for a word that says nothing, and no cargo ran" "$(grep -c 'cargo test' "$LANE_TEST_LOG")" 0
O=$(cd "$HW/lane-whole/packages/gpu_engine/rust" && unset ANICEL_WHOLE \
  && bash "$E/home/tool/cargo_turn.sh" test --workspace 2>&1; echo "[exit $?]")
has "nor by cargo's turn, called past lane.sh" "$O" "[exit 2]"
O=$(cd "$HW/lane-whole/packages/gpu_engine/rust" && unset ANICEL_WHOLE \
  && bash "$E/home/tool/cargo_turn.sh" test -p media 2>&1; echo "[exit $?]")
has "one crate's own are asked of nobody" "$O" "[exit 0]"
: > "$LANE_TEST_LOG"; rm -f "$E/cache/anicel/whole_runs.tsv"
O=$(ANICEL_WHOLE="seeing it whole" out "$E/home" crate whole)
check "with its reason it runs" "$(cargo_runs lane-whole)" 1
check "and the reason is kept, once" "$(grep -c 'seeing it whole' "$E/cache/anicel/whole_runs.tsv")" 1
O=$(unset ANICEL_WHOLE; out "$E/home" land whole)
has "a land asks nobody for one" "$O" "merged work/whole"
has "and its structure tests say whose they are" "$(tail -n 1 "$LANE_TEST_LOG.structure")" "착지의 관문"
quiet "$E/home" open lump
for n in $(seq 41); do git -C "$HW/lane-lump" commit -q --allow-empty -m "commit $n"; done
BEFORE=$(git -C "$E/home" rev-parse master); N=$(gates_run)
O=$(out "$E/home" land lump)
has "a land of 41 commits wants to say why" "$O" "41 commits in one land, over 40"
check "before a gate ran" "$(( $(gates_run) - N ))" 0
check "master did not move" "$(git -C "$E/home" rev-parse master)" "$BEFORE"
O=$(out "$E/home" firm lump)
has "and is not firm without it" "$O" "41 commits in one land, over 40"
check "nor in the line" "$(ls "$E/home/.git/lane-firm" | wc -l | tr -d ' ') $(( $(gates_run) - N ))" "0 0"
# What a bundle laid it on and never landed is not its own.
quiet "$E/home" open over; git -C "$HW/lane-over" reset -q --hard work/lump
git -C "$E/home" update-ref refs/lane-below/over work/lump; commit "$HW/lane-over" over.txt over
O=$(out "$E/home" land over)
has "🚨a lane left lying on 41 others' commits is no lump" "$O" "its own commits alone"
check "and lands with its own alone" "$(git -C "$E/home" rev-list --count "$BEFORE..master") $(went over)" "1 gone"
O=$(LANE_LUMP="one change, all of it" out "$E/home" firm lump)
has "firm with it, its land reads it where it is written" "$O" "41 commits in one land — one change, all of it"
has "then lands" "$O" "merged work/lump"
# A lock of seven crates from the registry and the workspace's own, and a
# machine that downloaded one of them. Of the six not here, four are built
# for this machine's platform — cpal; windows-only, which the member
# declares for Windows; dasp_sample through cpal's index entry, and
# host-only, which that entry declares for this machine's triple — and two
# for others': android-only, which the member declares for Android, and
# alsa, which cpal's index entry declares for Linux.
# 🆕And two crates from git (2026-12-09, the-fx-sdk-zip-has-no-public-path):
# fx_wgsl, whose commit no database in the cargo home holds, is named by
# the lock's source; have-git, whose commit one does, is not.
quiet "$E/home" open absent; mkdir -p "$HW/lane-absent/packages/gpu_engine/rust"
REGISTRY='source = "registry+https://github.com/rust-lang/crates.io-index"'
SDK='git+https://example.invalid/anicel-fx-sdk?tag=v2.1.0#bd1f7fbd8719e28c4a2a6532472f45de055e3792'
git init -q "$E/have-sdk" && git -C "$E/have-sdk" commit -q --allow-empty -m "held"
HAVE_GIT="git+https://example.invalid/have-sdk.git?tag=v1#$(git -C "$E/have-sdk" rev-parse HEAD)"
mkdir -p "$E/cargo-home/git/db"
git clone -q --bare "$E/have-sdk" "$E/cargo-home/git/db/have-sdk-0123456789abcdef"
printf '%s\n' '[[package]]' 'name = "alsa"' 'version = "0.11.0"' "$REGISTRY" '' \
  '[[package]]' 'name = "android-only"' 'version = "1.0.0"' "$REGISTRY" '' \
  '[[package]]' 'name = "cpal"' 'version = "0.18.2"' "$REGISTRY" \
  'dependencies = [' ' "alsa",' ' "dasp_sample",' ' "host-only",' ']' '' \
  '[[package]]' 'name = "dasp_sample"' 'version = "0.11.0"' "$REGISTRY" '' \
  '[[package]]' 'name = "fx_wgsl"' 'version = "2.1.0"' "source = \"$SDK\"" '' \
  '[[package]]' 'name = "gpu_engine"' 'version = "0.1.0"' \
  'dependencies = [' ' "android-only",' ' "cpal",' ' "fx_wgsl",' ' "have",' ' "have-git",' \
  ' "windows-only",' ']' '' \
  '[[package]]' 'name = "have"' 'version = "1.0.0"' "$REGISTRY" '' \
  '[[package]]' 'name = "have-git"' 'version = "1.0.0"' "source = \"$HAVE_GIT\"" '' \
  '[[package]]' 'name = "host-only"' 'version = "1.0.0"' "$REGISTRY" '' \
  '[[package]]' 'name = "windows-only"' 'version = "1.0.0"' "$REGISTRY" \
  > "$HW/lane-absent/packages/gpu_engine/rust/Cargo.lock"
git -C "$HW/lane-absent" add packages/gpu_engine/rust/Cargo.lock
git -C "$HW/lane-absent" commit -q -m "a crate this machine has not downloaded"
mkdir -p "$E/cargo-home/registry/cache/index.crates.io-0"
: > "$E/cargo-home/registry/cache/index.crates.io-0/have-1.0.0.crate"
# The index entries cargo resolved them from, as its cache keeps them: a
# header, then a version and its JSON, each ended by a zero byte.
entry() {  # entry <folder under .cache> <name> <version> <deps JSON>
  mkdir -p "$E/cargo-home/registry/index/index.crates.io-0/.cache/$1"
  printf '\003\002\0\0\0etag\0%s\0%s\0' "$3" \
    "{\"name\":\"$2\",\"vers\":\"$3\",\"deps\":[$4],\"cksum\":\"0\",\"features\":{}}" \
    > "$E/cargo-home/registry/index/index.crates.io-0/.cache/$1/$2"
}
entry cp/al cpal 0.18.2 '{"name":"alsa","req":"^0.11","target":"cfg(target_os = \"linux\")","kind":"normal"},{"name":"dasp_sample","req":"^0.11","target":null,"kind":"normal"},{"name":"host-only","req":"^1","target":"x86_64-lane-test","kind":"normal"}'
entry da/sp dasp_sample 0.11.0 ''
entry ha/ve have 1.0.0 ''
BEFORE=$(git -C "$E/home" rev-parse master)
# Spelled as Windows spells it, where it can be: the main PC's is D:\rust\cargo.
HOME_SPELT="$(cygpath -w "$E/cargo-home" 2>/dev/null || echo "$E/cargo-home")"
O=$(CARGO_HOME="$HOME_SPELT" LANE_TEST_CARGO=absent out "$E/home" land absent)
has "a crate lane whose build takes a crate not downloaded here is refused" \
  "$O" "has not downloaded every crate its build takes — this is refusal 8"
has "and it names the crates this machine's build takes, for its cfg, its triple and through a crate" \
  "$O" "Not here: cpal-0.18.2 dasp_sample-0.11.0 $SDK host-only-1.0.0 windows-only-1.0.0 "
lacks "and not the one that is here" "$O" "have-1.0.0"
lacks "nor the git source whose commit the cargo home holds" "$O" "have-sdk"
lacks "nor the workspace's own" "$O" "gpu_engine-0.1.0"
lacks "nor one a member takes for another platform" "$O" "android-only"
lacks "nor one a crate takes for another platform" "$O" "alsa"
has "and the command that would download this platform's alone" "$O" \
  "cargo fetch --locked --target x86_64-lane-test)"
has "and the cargo home it looked in" "$O" \
  "Looked in: $HOME_SPELT/registry/cache · $HOME_SPELT/git/db "
check "master did not move" "$(git -C "$E/home" rev-parse master)" "$BEFORE"

say "U NOBODY IS ASKED FOR A LOGIN: every call that reached the mirror in this whole run"
check "LIVENESS — the run reached the mirror, on both machines, every way" \
  "$(grep -o ' \(push\|fetch\|ls-remote\) ' "$LANE_TEST_LOG.mirror" 2>/dev/null | sort -u | tr -d ' ' | tr '\n' ' ')" "fetch ls-remote push "
check "and not one call could ask" "$(grep -v 'prompt=0 gcm=Never$' "$LANE_TEST_LOG.mirror" | head -3 | tr '\n' ' ')" ""

say "V NOTHING IS DOWNLOADED: a lane resolves offline, and its gates run on what it resolved"
# A lock of two packages from pub and one from the SDK, and a machine whose
# pub cache has one of them.
quiet "$E/home" open pubs
printf '%s\n' 'packages:' '  args:' '    dependency: transitive' '    description:' \
  '      name: args' '      url: "https://pub.dev"' '    source: hosted' '    version: "2.5.0"' \
  '  flutter:' '    dependency: "direct main"' '    description: flutter' '    source: sdk' \
  '    version: "0.0.0"' '  have:' '    dependency: transitive' '    description:' \
  '      name: have' '      url: "https://pub.dev"' '    source: hosted' '    version: "1.0.0"' \
  'sdks:' '  dart: ">=3.5.0 <4.0.0"' > "$HW/lane-pubs/pubspec.lock"
git -C "$HW/lane-pubs" add pubspec.lock
git -C "$HW/lane-pubs" commit -q -m "a package this machine has not downloaded"
mkdir -p "$E/pub-cache/hosted/pub.dev/have-1.0.0"
: > "$LANE_TEST_LOG"; BEFORE=$(git -C "$E/home" rev-parse master)
O=$(PUB_CACHE="$E/pub-cache" LANE_TEST_FLUTTER=absent out "$E/home" land pubs)
has "a lane whose lock names a package not downloaded here is refused" \
  "$O" "has not downloaded every package the locks name — this is refusal 3"
has "and it names the package" "$O" "Not here: args-2.5.0 "
has "and the pub cache it looked in" "$O" "Looked in: $E/pub-cache/hosted "
lacks "and not the one that is here" "$O" "have-1.0.0"
lacks "nor the SDK's" "$O" "flutter-0.0.0"
has "and the command that would download it" "$O" "flutter pub get)"
check "before a gate ran" "$(gates_run)" 0
check "master did not move" "$(git -C "$E/home" rev-parse master)" "$BEFORE"
O=$(out "$E/home" land pubs)
has "with the package here, it lands" "$O" "merged work/pubs"
O=$(PUB_CACHE="$E/pub-cache" LANE_TEST_FLUTTER=absent out "$E/home" open pubs2)
has "and a lane cut from that trunk is refused too, naming it" "$O" "Not here: args-2.5.0 "
lacks "where opening a lane is no refusal of the gates'" "$O" "this is refusal"
O=$(PUB_CACHE="$E/pub-cache" LANE_TEST_FLUTTER=absent_package out "$E/home" open pubs3)
has "as it is when the miss is in a package the app does not depend on" "$O" "Not here: args-2.5.0 "
quiet "$E/home" open pubt; commit "$HW/lane-pubt" t.txt "a lane the trunk resolves after"
O=$(LANE_TEST_FLUTTER=absent_trunk out "$E/home" land pubt)
has "a miss in the trunk after a land is the next open's: the land stands" "$O" "merged work/pubt"
has "and says it landed" "$O" "[exit 0]"

say "W A CHECKOUT'S OWN RESOLVER IS NOT ASKED: furnish resolves with the trunk's, offline"
# A checkout older than the offline fix holds a resolver that drops what it
# is handed (b60cbd54d's): furnished with it, it resolved online (관제
# 2026-11-07, 캔버스 베이스 22:14 — the Surface downloaded code_assets 2.2.0).
quiet "$E/home" open oldpub
printf '%s\n' '#!/usr/bin/env bash' 'checkout="${1:-.}"' 'for package in packages/gpu_engine; do' \
  '  [ -f "$checkout/$package/pubspec.yaml" ] || continue' \
  '  (cd "$checkout" && flutter pub get --directory "$package") || exit 1' 'done' \
  > "$HW/lane-oldpub/tool/resolve_packages.sh"
git -C "$HW/lane-oldpub" commit -q -am "the resolver before it passed its flags on"
quiet "$E/home" furnish "$HW/lane-oldpub"
check "furnished, its packages resolve offline" \
  "$(grep -c '^lane-oldpub flutter pub get --offline --directory packages/gpu_engine' "$LANE_TEST_LOG")" 2
check "and never as its own resolver would have them" \
  "$(grep -c '^lane-oldpub flutter pub get --directory' "$LANE_TEST_LOG")" 0
# The whole run: every open, receive, gate, land and furnish above.
check "not one crate or package could be downloaded" \
  "$(cat "$LANE_TEST_LOG.downloads" 2>/dev/null | head -3 | tr '\n' ' ')" ""
check "LIVENESS — and the packages the app does not depend on were resolved" \
  "$(grep -q 'pub get --offline --directory packages/gpu_engine' "$LANE_TEST_LOG" && echo resolved)" resolved

say "X A LINK IN A LANE GOES WITH IT, AND WHAT IT POINTS AT STAYS: drop and land empty no folder outside the lane"
# The engine's build hook stands a junction in a lane into the trunk's hook
# folder while it builds, and a run killed there leaves it standing; Git for
# Windows' `worktree remove` deleted through one
# (the-hook-folder-lost-an-android-dep-file, 2026-11-08). Under build/,
# which the scratch trunk ignores, so the lane is clean to land.
link_into() {  # link_into <link> <folder>: a junction on Windows, as the hook's
  if command -v cygpath >/dev/null 2>&1; then
    cmd //c mklink //J "$(cygpath -w "$1")" "$(cygpath -w "$2")" >/dev/null
  else
    ln -s "$2" "$1"
  fi
}
SHARED="$E/shared"; mkdir -p "$SHARED"; echo kept > "$SHARED/kept"
quiet "$E/home" open linkd; mkdir -p "$HW/lane-linkd/build"
link_into "$HW/lane-linkd/build/target" "$SHARED"
check "LIVENESS — the link reads the folder" "$(cat "$HW/lane-linkd/build/target/kept")" kept
quiet "$E/home" drop linkd
check "a dropped lane takes nothing through its link" "$(ls "$SHARED")" kept
check "and is gone" "$(test -e "$HW/lane-linkd" && echo there || echo gone)" gone
quiet "$E/home" open linkl; commit "$HW/lane-linkl" x.txt "a lane with a link"
mkdir -p "$HW/lane-linkl/build"; link_into "$HW/lane-linkl/build/target" "$SHARED"
O=$(out "$E/home" land linkl)
has "a lane with a link lands" "$O" "merged work/linkl"
check "and takes nothing through it either" "$(ls "$SHARED")" kept

say "X2 A NEW LANE'S build/ STANDS WHERE THE MACHINE SAYS, AND GOES WITH ITS LANE ALONE"
mkdir -p "$E/builds/lane-other" "$E/builds/kept"; echo mine > "$E/builds/kept/a"; echo "$E/builds" > "$E/cache/anicel/lane_builds"
quiet "$E/home" open far
echo made > "$HW/lane-far/build/made"
check "what its build makes stands there" "$(cat "$E/builds/lane-far/made")" made
check "and the lane is clean" "$(git -C "$HW/lane-far" status --porcelain | wc -l | tr -d ' ')" 0
quiet "$E/home" open far2; commit "$HW/lane-far2" far2.txt far2
quiet "$E/home" drop far
check "dropped, its build goes with it" "$(ls "$E/builds" | tr '\n' ' ')" "kept lane-far2 lane-far2.lane lane-other "
O=$(out "$E/home" land far2)
check "🚨landed too, and nothing that is no lane's" "$(went far2) $(ls "$E/builds" | tr '\n' ' ') $(cat "$E/builds/kept/a")" "gone kept lane-other  mine"
quiet "$E/home" open other
check "⛔a folder somebody else made is not taken" "$([ -L "$HW/lane-other/build" ] && echo link || echo own) $(ls "$E/builds/lane-other" | wc -l | tr -d ' ')" "own 0"
quiet "$E/home" drop other; rm -f "$E/cache/anicel/lane_builds"
quiet "$E/home" open near; check "where the machine says nothing it stands in the lane" "$([ -L "$HW/lane-near/build" ] && echo link || echo own)" own
quiet "$E/home" drop near

say "Y A LONG LAND KEEPS ITS TURN, AND ONE THAT LOST IT STOPS: its age is its newest sign of life, and a land gives back only its own turn"
# (관제 2026-11-12, card a-long-land-loses-its-turn-at-45-minutes:
# `tile-blocks-on-rust`'s native gate went 61 minutes, a Surface lane took
# its turn at 45, and the first land ran on beside it.)
T="$E/home/.git/lane-land.turn"
sleep 300 & HOLDER=$!
mkdir -p "$T"; echo "$HOLDER" > "$T/pid"
touch -d '2 hours ago' "$T/pid"  # taken two hours ago — and the turn stamped just now
quiet "$E/home" open y1; commit "$HW/lane-y1" y1.txt "y1"
BEFORE=$(git -C "$E/home" rev-parse master)
O=$(cd "$E/home" && timeout 15 bash tool/lane.sh land y1 2>&1)
has "a turn two hours old whose land moved on lately is not taken over" "$O" "another lane is landing"
check "its holder keeps it" "$(cat "$T/pid" 2>/dev/null)" "$HOLDER"
check "and nothing landed beside it" "$(git -C "$E/home" rev-parse master)" "$BEFORE"
touch -d '2 hours ago' "$T"
O=$(out "$E/home" land y1)
has "with no sign of life for 45 minutes, its holder alive or not, it is taken over" "$O" "merged work/y1"
check "and given back" "$(ls -d "$T" 2>/dev/null | wc -l | tr -d ' ')" 0
quiet "$E/home" open y2; commit "$HW/lane-y2" y2.txt "y2"
BEFORE=$(git -C "$E/home" rev-parse master)
( LANE_TEST_FLUTTER=slow out "$E/home" land y2 > "$E/land_y2.txt" ) &
LANDING=$!
for _ in $(seq 1 40); do [ -f "$T/pid" ] && break; sleep 0.25; done
echo "$HOLDER" > "$T/pid"
wait "$LANDING"
O=$(cat "$E/land_y2.txt")
has "a land whose turn was taken over stops at its next step" "$O" "turn was taken over"
check "and lands nothing" "$(git -C "$E/home" rev-parse master)" "$BEFORE"
check "the turn it lost stays with the land that took it" "$(cat "$T/pid" 2>/dev/null)" "$HOLDER"
kill "$HOLDER" 2>/dev/null; rm -rf "$T"
O=$(out "$E/home" land y2)
has "and it lands once that land is done" "$O" "merged work/y2"

say "Z FIRST COME, FIRST SERVED: a land that comes the moment the turn is free waits behind one that was waiting, and a killed waiter's ticket holds no one back"
# (관제 2026-11-14 05:31, card a-land-takes-its-turn-before-one-that-waited:
# a land waiting since 04:53 was passed by a Surface lane that came at 05:09.)
sleep 300 & HOLDER=$!
mkdir -p "$T"; echo "$HOLDER" > "$T/pid"
quiet "$E/home" open z1; commit "$HW/lane-z1" z1.txt "z1"
quiet "$E/home" open z2; commit "$HW/lane-z2" z2.txt "z2"
( out "$E/home" land z1 > "$E/land_z1.txt" ) &
for _ in $(seq 1 80); do [ -n "$(ls "$T.line" 2>/dev/null)" ] && break; sleep 0.25; done
sleep 1
kill "$HOLDER" 2>/dev/null; rm -rf "$T"
( out "$E/home" land z2 > "$E/land_z2.txt" ) &
wait
Z1=$(cat "$E/land_z1.txt"); Z2=$(cat "$E/land_z2.txt")
# The one that waited takes the one that came later into its bundle, on top
# of its own (3 THE LINE IS A BUNDLE) — or, had it tried the turn before the
# later one stood in the line, lands before it alone.
check "the one that waited lands" "$(printf '%s' "$Z1" | grep -cE 'merged (work/z1 |z1 z2 )')" 1
has "the one that came later lands" "$Z2" "merged work/z2"
check "and the one that waited landed first" "$(git -C "$E/home" log --format=%s -2 master | tr '\n' ' ')" "z2 z1 "
has "the one that came later waited for it" "$Z2" "another lane is landing"
check "no ticket is left in the line" "$(ls "$T.line" 2>/dev/null | wc -l | tr -d ' ')" 0
mkdir -p "$T.line"; : > "$T.line/1000000000-999999"
quiet "$E/home" open z3; commit "$HW/lane-z3" z3.txt "z3"
O=$(cd "$E/home" && timeout 120 bash tool/lane.sh land z3 2>&1)
has "a killed waiter's ticket holds no one back" "$O" "merged work/z3"
check "and goes" "$(ls "$T.line" 2>/dev/null | wc -l | tr -d ' ')" 0

say "1 A BUNDLE: the lanes queued together stack, and the gates run once on the top — a lane that conflicts is left out as it was, and a red one is found by halving, refused, and the lanes after it land without it"
for n in 1 2 3; do quiet "$E/home" open "b$n"; commit "$HW/lane-b$n" "b$n.txt" "b$n"; done
G0=$(gates_run)
rm -f "$LANE_TEST_LOG.priority"
O=$(LANE_TEST_PRIORITY=1 out "$E/home" land b1 b2 b3)
has "three lanes land together" "$O" "merged b1 b2 b3"
if command -v powershell.exe >/dev/null 2>&1; then
  check "and their gates ran at a land's class too" "$(gates_class)" "BelowNormal "
fi
has "and say so" "$O" "[exit 0]"
check "under one run of the gates" "$(( $(gates_run) - G0 ))" 2
check "in their order, master at the last" "$(git -C "$E/home" log --format=%s -3 master | tr '\n' ' ')" "b3 b2 b1 "
check "and none of them is left" "$(ls -d "$HW"/lane-b* 2>/dev/null | wc -l | tr -d ' ')" 0
quiet "$E/home" open c1; commit "$HW/lane-c1" c.txt "c1's c"
quiet "$E/home" open c2; commit "$HW/lane-c2" c.txt "c2's c"
quiet "$E/home" open c3; commit "$HW/lane-c3" c3.txt "c3"
C2=$(git -C "$HW/lane-c2" rev-parse HEAD)
O=$(out "$E/home" land c1 c2 c3)
has "a lane that conflicts with the ones before it is left out" "$O" "left out, a conflict — c2"
has "the others land" "$O" "landed — c1 c3"
has "and the land says not all of them did" "$O" "[exit 1]"
check "the one left out is as it was" "$(git -C "$HW/lane-c2" rev-parse HEAD)" "$C2"
check "and clean" "$(git -C "$HW/lane-c2" status --porcelain | wc -l | tr -d ' ')" 0
quiet "$E/home" drop c2
quiet "$E/home" open r1; commit "$HW/lane-r1" r1.txt "r1"
quiet "$E/home" open r2; commit "$HW/lane-r2" breaks.txt "r2 breaks the build"
quiet "$E/home" open r3; commit "$HW/lane-r3" r3.txt "r3"
quiet "$E/home" open r4; commit "$HW/lane-r4" r4.txt "r4"
G0=$(gates_run)
O=$(LANE_TEST_FLUTTER=red_with out "$E/home" land r1 r2 r3 r4)
has "the red lane is found and refused" "$O" "refused, red — r2"
has "the lanes before it and after it land" "$O" "landed — r1 r3 r4"
has "and the land says not all of them did" "$O" "[exit 1]"
check "master holds them, and not the red one" \
  "$(git -C "$E/home" log --format=%s -3 master | tr '\n' ' ')" "r4 r3 r1 "
check "nor its file" "$([ -e "$E/home/breaks.txt" ] && echo there || echo gone)" gone
# The top (red), the halves down to r2 (r2 red, r1 green), then r3 and r4
# again without it: four runs of the gates, two runs each.
check "found by halving: four runs of the gates in all" "$(( $(gates_run) - G0 ))" 8
check "the red lane stays, on the lane that landed before it" \
  "$(git -C "$HW/lane-r2" rev-parse HEAD~1)" "$(git -C "$E/home" rev-parse master~2)"
check "with its own commit alone" "$(git -C "$HW/lane-r2" log --format=%s master..HEAD | tr '\n' ' ')" "r2 breaks the build "
# 🚨THE WRITER GOES DOWN FIRST: what is red was written by one of them alone.
mkdir -p "$E/home/test"; commit "$E/home" test/t_test.dart "a test of the trunk"
for n in w1 w2 w3; do quiet "$E/home" open "$n"; done
commit "$HW/lane-w1" w1.txt w1; commit "$HW/lane-w3" w3.txt w3
mkdir -p "$HW/lane-w2/test"; commit "$HW/lane-w2" test/t_test.dart "w2 wrote it red"
W2=$(git -C "$HW/lane-w2" rev-parse HEAD)
G0=$(gates_run)
O=$(LANE_TEST_RED_WHERE=w2 LANE_TEST_WORDS='test/t_test.dart\tit is red — no\n' out "$E/home" land w1 w2 w3)
has "the lane that wrote the red test goes down, and is named with it" "$O" \
  "work/w2 wrote what is red — test/t_test.dart — and goes down alone"
has "the others land as one" "$O" "merged w1 w3"
has "and the land says both" "$O" "refused, red — w2"
# The red one is counted by its analysis alone: a stand-in red in words ends
# before it says it was asked.
check "two runs of the gates in all" "$(( $(gates_run) - G0 ))" 3
check "it is as it was, off the lanes before it" \
  "$(git -C "$HW/lane-w2" rev-parse HEAD) $(git -C "$E/home" rev-parse -q --verify refs/lane-below/w2)" "$W2 "
check "with the red's logs by it" "$(cut -f1 "$HW/lane-w2/build/lane-red-words")" "test/t_test.dart"
quiet "$E/home" open w4; commit "$HW/lane-w4" w4.txt w4
quiet "$E/home" open w5; commit "$HW/lane-w5" breaks.txt "w5 breaks what it did not write"
O=$(LANE_TEST_RED_WHERE=breaks LANE_TEST_WORDS='test/t_test.dart\tit is red — no\n' out "$E/home" land w4 w5)
check "red in what none of them wrote, the halving finds it" \
  "$(grep -c 'wrote what is red' <<<"$O") $(grep -o 'refused, red — [a-z0-9]*' <<<"$O") $(went w4)" "0 refused, red — w5 gone"
quiet "$E/home" drop w2; quiet "$E/home" drop w5
# Two of them wrote a red each, one of these a scan of every test, which none
# wrote: its own words name whose line it is red for.
for n in w6 w7 w8; do quiet "$E/home" open "$n"; done
mkdir -p "$HW/lane-w6/test" "$HW/lane-w7/test"; commit "$HW/lane-w6" test/t_test.dart "w6 wrote it red"
commit "$HW/lane-w7" test/w7_test.dart "w7 starts a process"; commit "$HW/lane-w8" w8.txt w8
SCAN7='test/scan_test.dart\tno test starts one — Expected: empty Actual: [ test\\\\w7_test.dart: run(), test/old_test.dart: run() ] a fight\n'
rm -f "$E/cache/anicel/gate_reds.tsv"
O=$(LANE_TEST_RED_WHERE=w6w7 LANE_TEST_WORDS="test/t_test.dart\\tit is red — no\\n$SCAN7" out "$E/home" land w6 w7 w8)
check "two lanes' reds take both down at once, and the third lands" \
  "$(grep -o 'wrote what is red' <<<"$O" | wc -l | tr -d ' ') $(grep -o 'refused, red — w6 w7' <<<"$O") $(went w8)" "2 refused, red — w6 w7 gone"
check "🚨and what held them is written down, for good" \
  "$(cut -f3 "$E/cache/anicel/gate_reds.tsv" | sort | tr '\n' ' ')" "test/scan_test.dart test/t_test.dart "
quiet "$E/home" drop w6; quiet "$E/home" open w9; commit "$HW/lane-w9" w9.txt w9
O=$(LANE_TEST_RED_WHERE=w6w7 LANE_TEST_WORDS="${SCAN7/Expected: empty/Expected: <1>}" out "$E/home" land w9 w7)
check "⛔words that list no offender name nobody" "$(grep -c 'wrote what is red' <<<"$O") $(went w9)" "0 gone"
quiet "$E/home" drop w7
# 🚨A COUNT THAT GREW NAMES NO FILE: the red test alone is asked of the lanes
# as they are laid, and the whole gates run twice, whoever it was.
for n in x1 x2 x3 x4 x5; do quiet "$E/home" open "$n"; commit "$HW/lane-$n" "$n.txt" "$n"; done
commit "$HW/lane-x2" grown.txt "x2 copies what stands"; X2=$(git -C "$HW/lane-x2" rev-parse HEAD)
A0=$(grep -c "flutter analyze" "$LANE_TEST_LOG")
O=$(LANE_TEST_RED_WHERE=grown LANE_TEST_WORDS='test/count_test.dart\tno more of them — Expected: <1> Actual: <2>\n' out "$E/home" land x1 x2 x3 x4 x5)
has "the lane they are red with goes down alone, and is named" "$O" "work/x2 is the first they are red with — test/count_test.dart — and goes down alone"
has "the others land as one" "$O" "merged x1 x3 x4 x5"
check "two whole runs of the gates, not a half's each" "$(( $(grep -c "flutter analyze" "$LANE_TEST_LOG") - A0 ))" 2
check "it is as it was, with the red's words by it" \
  "$(git -C "$HW/lane-x2" rev-parse HEAD) $(cut -f1 "$HW/lane-x2/build/lane-red-words")" "$X2 test/count_test.dart"
quiet "$E/home" drop x2
# A lane sent stacked on the one before it (관제 2026-11-18 03:35, the name
# tag fold and the pan keys): its history holds the lower lane's commits as
# they were sent. The lower lane is rebased first, so those old commits are
# copies now; laid again on their copies, a later edit of the same lines
# conflicts with an earlier one — and the stacked lane read as left out.
# stack <lower> <upper>: a file of lines on the trunk; below, two edits of
# one of its lines; above, a file of its own. Then the trunk moves within the
# lines around that edit, so the lower lane's copies differ from it as sent.
stack() {
  printf 'a\nb\nc\nd\ne\nf\ng\n' > "$E/home/$1.txt"
  git -C "$E/home" add "$1.txt"; git -C "$E/home" commit -q -m "$1.txt on the trunk"
  quiet "$E/home" open "$1"
  sed -i 's/^b$/B/' "$HW/lane-$1/$1.txt"; git -C "$HW/lane-$1" commit -qam "$1 one"
  sed -i 's/^B$/BB/' "$HW/lane-$1/$1.txt"; git -C "$HW/lane-$1" commit -qam "$1 two"
  quiet "$E/home" open "$2"
  git -C "$HW/lane-$2" reset -q --hard "work/$1"
  commit "$HW/lane-$2" "$2.txt" "$2"
  sed -i 's/^e$/E/' "$E/home/$1.txt"; git -C "$E/home" commit -qam "the trunk moves under $1"
}
stack s1 s2
O=$(out "$E/home" land s1 s2)
has "a lane stacked on the one before it lands with it" "$O" "merged s1 s2"
has "and says so" "$O" "[exit 0]"
check "each commit once, in its order" \
  "$(git -C "$E/home" log --format=%s -4 master | tr '\n' ' ')" "s2 s1 two s1 one the trunk moves under s1 "
# One the lane below was mended under, after the upper was laid on it: its
# end is another commit, and the upper holds the old one.
stack q1 q2
sed -i 's/^BB$/BBB/' "$HW/lane-q1/q1.txt"; git -C "$HW/lane-q1" commit -qa --amend --no-edit
O=$(out "$E/home" land q1 q2)
has "a lane on an earlier one's old end lands with the mended" "$O" "merged q1 q2"
check "and a land nobody called firm says nothing of the line's files" \
  "$(grep -c 'lane-firm' <<<"$O")" 0
check "each commit once, and the mended one" \
  "$(git -C "$E/home" log --format=%s -4 master | tr '\n' ' ')$(sed -n 2p "$E/home/q1.txt")" "q2 q1 two q1 one the trunk moves under q1 BBB"
stack t1 t2
quiet "$E/home" land t1
check "the lower lane landed first, as a copy" \
  "$(git -C "$E/home" log --format=%s -1 master)" "t1 two"
O=$(out "$E/home" land t2)
has "a stacked lane lands alone after the one below it landed" "$O" "merged work/t2"
has "and says it laid its own commits alone" "$O" "its own commits alone"
check "its own commit, once" \
  "$(git -C "$E/home" log --format=%s -4 master | tr '\n' ' ')" "t2 t1 two t1 one the trunk moves under t1 "

say "2 THE TRUNK'S PACKAGES FOLLOW ITS PUBSPEC: a land, a bundle or a sync that moves it resolves the trunk again, offline — and one that moves neither file asks nothing"
# The app's own offline resolution in checkout $1, as many times as it ran.
resolved_in() { grep -c "^$1 flutter pub get --offline\$" "$LANE_TEST_LOG"; }
# A resolution made now, and one made an hour before whatever comes next.
fresh() { mkdir -p "$1/.dart_tool"; : > "$1/.dart_tool/package_config.json"; }
stale() { fresh "$1"; touch -d '1 hour ago' "$1/.dart_tool/package_config.json"; }
quiet "$E/home" open tn; commit "$HW/lane-tn" tn.txt "a lane that moves no pubspec"
fresh "$E/home"; : > "$LANE_TEST_LOG"
O=$(out "$E/home" land tn)
has "a lane that moves no pubspec lands" "$O" "merged work/tn"
check "and the trunk is not resolved again" "$(resolved_in home)" 0
lacks "nor says so" "$O" "pubspec moved"
quiet "$E/home" open tl; commit "$HW/lane-tl" pubspec.lock "a lock that moved"
stale "$E/home"; : > "$LANE_TEST_LOG"
O=$(out "$E/home" land tl)
has "a lane that moves the lock lands" "$O" "merged work/tl"
check "and the trunk is resolved again, once" "$(resolved_in home)" 1
has "and says so" "$O" "the trunk's pubspec moved — its packages are resolved again, offline"
quiet "$E/home" open ty; commit "$HW/lane-ty" pubspec.yaml "name: app"
stale "$E/home"; : > "$LANE_TEST_LOG"
O=$(out "$E/home" land ty)
check "as it is when the lane moves the pubspec" "$(resolved_in home)" 1
quiet "$E/home" open tf; commit "$HW/lane-tf" pubspec.lock "a lock the trunk cannot resolve"
stale "$E/home"; : > "$LANE_TEST_LOG"
O=$(LANE_TEST_FLUTTER=absent_trunk_app out "$E/home" land tf)
has "a trunk that does not resolve keeps the land" "$O" "merged work/tf"
has "and the land says it landed" "$O" "[exit 0]"
has "and that the trunk's list is the old one" "$O" "did not resolve offline"
has "and what fixes it" "$O" "till a Pub get there"
quiet "$E/home" open tk1; commit "$HW/lane-tk1" pubspec.lock "a bundle's lock"
quiet "$E/home" open tk2; commit "$HW/lane-tk2" tk2.txt "beside it"
stale "$E/home"; : > "$LANE_TEST_LOG"
O=$(out "$E/home" land tk1 tk2)
has "a bundle that moves the lock lands" "$O" "merged tk1 tk2"
check "and the trunk is resolved again, once for the bundle" "$(resolved_in home)" 1
quiet "$E/away" sync; fresh "$E/away"; : > "$LANE_TEST_LOG"
quiet "$E/away" sync
check "an away machine's sync that moves no pubspec resolves nothing" "$(resolved_in away)" 0
quiet "$E/home" open ts; commit "$HW/lane-ts" pubspec.lock "a lock the away machine takes"
quiet "$E/home" land ts
stale "$E/away"; : > "$LANE_TEST_LOG"
O=$(out "$E/away" sync)
check "and one that moves the lock resolves the away machine's trunk again" "$(resolved_in away)" 1
has "and says so" "$O" "the trunk's pubspec moved — its packages are resolved again, offline"
# 🆕PUB WRITES NOTHING WHEN NOTHING CHANGED (관제 2026-12-18, 🤖검증 실패
# 2026-12-17 11:04): a pubspec that moved where the resolution did not left
# the trunk's list older than it for good, and every land after resolved it
# again in the user's studio checkout. Resolved once, it is stamped.
quiet "$E/home" open tw1; commit "$HW/lane-tw1" tw1.txt "a land after a pubspec pub wrote nothing for"
stale "$E/home"; rm -f "$E/home/.dart_tool/lane-pub-resolved"; : > "$LANE_TEST_LOG"
O=$(LANE_TEST_PUB=unchanged out "$E/home" land tw1)
check "a trunk whose list is older than its pubspec, never stamped, is resolved once" "$(resolved_in home)" 1
quiet "$E/home" open tw2; commit "$HW/lane-tw2" tw2.txt "the next land, which moves no pubspec"
: > "$LANE_TEST_LOG"
O=$(LANE_TEST_PUB=unchanged out "$E/home" land tw2)
has "the next land that moves no pubspec lands" "$O" "merged work/tw2"
check "and though pub wrote nothing, the trunk is not resolved again" "$(resolved_in home)" 0
lacks "nor says so" "$O" "pubspec moved"
check "nor are the packages the app does not depend on" \
  "$(grep -c '^home flutter pub get --offline --directory packages/gpu_engine' "$LANE_TEST_LOG")" 0
quiet "$E/home" open tw3; commit "$HW/lane-tw3" packages/gpu_engine/pubspec.yaml "name: gpu_engine # moved"
: > "$LANE_TEST_LOG"
quiet "$E/home" land tw3
check "a land that moves a package's pubspec resolves that package, once" \
  "$(grep -c '^home flutter pub get --offline --directory packages/gpu_engine' "$LANE_TEST_LOG")" 1
check "and not the app, whose pubspec did not move" "$(resolved_in home)" 0

say "3 THE LINE IS A BUNDLE: the land that takes the turn takes the lanes waiting in the line, each told what became of its own — a red one refused, one left out back to land alone, and neither a ticket that names no lane nor a dead land's taken"
# (관제 2026-12-16 for 유저 06:2x 「메인pc 레인도 묶어서 착지하면 안되나?」,
# card the-land-turn-takes-every-waiting-lane-as-one-bundle.)
# in_line <lane>…: a land holds the turn while one land for each lane named
# comes into the line, in that order; then it lets go, and the lands run to
# their end — and the land of the lane LATE names comes into the line once
# the land that took the turn has taken the others. Each one's output is in
# $E/land_<lane>.txt. With KILL_TAKER, the land that took the turn is killed
# outright once its gates run.
in_line() {
  local name pids=() holder g0
  sleep 300 & holder=$!
  mkdir -p "$T"; echo "$holder" > "$T/pid"
  for name in "$@"; do
    ( out "$E/home" land "$name" > "$E/land_$name.txt" ) & pids+=($!)
    for _ in $(seq 1 1200); do grep -qx "$name" "$T.line"/* 2>/dev/null && break; sleep 0.25; done
    sleep 1
  done
  g0=$(gates_run)
  kill "$holder" 2>/dev/null; rm -rf "$T"
  if [ -n "${KILL_TAKER:-}" ]; then
    for _ in $(seq 1 1200); do [ "$(gates_run)" -gt "$g0" ] && break; sleep 0.25; done
    kill -9 "$(cat "$T/pid")"
  fi
  if [ -n "${LATE:-}" ]; then
    for _ in $(seq 1 1200); do [ -n "$(ls "$T.taken" 2>/dev/null)" ] && break; sleep 0.25; done
    ( out "$E/home" land "$LATE" > "$E/land_$LATE.txt" ) & pids+=($!)
  fi
  wait "${pids[@]}"
}
for n in 1 2 3 4; do quiet "$E/home" open "q$n"; commit "$HW/lane-q$n" "q$n.txt" "q$n"; done
echo "nobody's" >> "$HW/lane-q4/q4.txt"
# A land waiting since before this script landed — or one back to land
# alone — names no lane on its ticket.
sleep 300 & OLD=$!
mkdir -p "$T.line"; : > "$T.line/9999999999-$OLD"
# A land that ended where its own trap never ran (killed outright, a stopped
# task) leaves its ticket behind in the line, naming a clean lane: its owner
# gave that land up, and no other land may land it.
# (검증/메인PC 2026-12-16: with take_the_waiting's living check gone, the
# whole section stayed green.)
quiet "$E/home" open q5; commit "$HW/lane-q5" q5.txt "q5"
sleep 0 & DEAD=$!; wait "$DEAD"
echo q5 > "$T.line/9999999998-$DEAD"
G0=$(gates_run)
# The gates take longer than a waiting land takes to look again, so each
# land taken looks at least once while its lanes are still being landed.
LANE_TEST_SLOW=12 in_line q1 q2 q3 q4
Q1=$(cat "$E/land_q1.txt"); Q2=$(cat "$E/land_q2.txt"); Q3=$(cat "$E/land_q3.txt"); Q4=$(cat "$E/land_q4.txt")
lacks "a land whose lane was taken waits for the land that took it to end" "$Q2" "back in the line"
has "the land that takes the turn takes the lanes waiting behind it — a clean worktree each" "$Q1" "come into this land's bundle — q2 q3 lane: a bundle of 3"
has "a lane with work nobody committed is left to its own land, which refuses it in its own words" "$Q4" "uncommitted changes in work/q4"
has "and ends so" "$Q4" "[exit 1]"
git -C "$HW/lane-q4" checkout -q -- . && quiet "$E/home" drop q4
has "and lands them with its own" "$Q1" "merged q1 q2 q3"
has "and says so" "$Q1" "[exit 0]"
check "under one run of the gates" "$(( $(gates_run) - G0 ))" 2
check "in the line's order, master at the last" "$(git -C "$E/home" log --format=%s -3 master | tr '\n' ' ')" "q3 q2 q1 "
check "and the trunk's log names every lane of the stack" \
  "$(git -C "$E/home" reflog -1 --format=%gs master)" "merge work/q1 work/q2 work/q3: Fast-forward"
has "a land whose lane was taken is told it landed" "$Q2" "merged work/q2 in the bundle of the land that took it"
has "and ends as a landed lane's land does" "$Q2" "[exit 0]"
has "every one of them" "$Q3" "merged work/q3 in the bundle of the land that took it"
has "every one of them ends so" "$Q3" "[exit 0]"
check "a dead land's ticket is not taken, though the lane it names is clean" \
  "$([ -f "$HW/lane-q5/.git" ] \
    && ! git -C "$E/home" log --format=%s master | grep -qx q5; echo $?)" 0
rm -f "$T.line/9999999998-$DEAD"; quiet "$E/home" drop q5
check "no lane of them is left" "$(ls -d "$HW"/lane-q* 2>/dev/null | wc -l | tr -d ' ')" 0
check "the ticket that names no lane was not taken" "$(ls "$T.taken" 2>/dev/null | wc -l | tr -d ' ')" 0
check "and waits on in the line, alone" "$(ls "$T.line" 2>/dev/null | tr '\n' ' ')" "9999999999-$OLD "
kill "$OLD" 2>/dev/null; rm -f "$T.line/9999999999-$OLD"
quiet "$E/home" open x; commit "$HW/lane-x" x.txt "x"
quiet "$E/home" open rr; commit "$HW/lane-rr" f.txt "rr's f"; commit "$HW/lane-rr" breaks.txt "rr breaks the build"
quiet "$E/home" open ll; commit "$HW/lane-ll" f.txt "ll's f"
quiet "$E/home" open ww; commit "$HW/lane-ww" ww.txt "ww"
G0=$(gates_run)
# ww comes into the line after x took the others, so it waits behind ll.
LATE=ww LANE_TEST_SLOW=12 LANE_TEST_FLUTTER=red_with in_line x rr ll
X=$(cat "$E/land_x.txt"); RR=$(cat "$E/land_rr.txt"); LL=$(cat "$E/land_ll.txt"); WW=$(cat "$E/land_ww.txt")
has "the taker's own lane lands past a red lane it took" "$X" "landed — x"
has "and the taker ends as its own lane's land does" "$X" "[exit 0]"
has "a red lane taken is told it was refused" "$RR" "is red on the lanes before it in the bundle of the land that took it — refused"
has "and says so as a bundle does" "$RR" "refused, red — rr"
has "and ends as its own red land would" "$RR" "[exit 1]"
has "a lane left out is told so, and goes back in the line" "$LL" "does not rebase onto the lanes before it in the bundle of the land that took it — back in the line, to land alone"
has "where it lands alone" "$LL" "merged work/ll ->"
has "and ends as a landed lane's land does" "$LL" "[exit 0]"
lacks "landing alone, it takes no land from the line" "$LL" "come into this land's bundle"
has "so the land waiting behind it lands after it, alone" "$WW" "merged work/ww ->"
has "and ends so" "$WW" "[exit 0]"
check "master holds the taker's lane and the ones that landed alone, not the red one" \
  "$(git -C "$E/home" log --format=%s -3 master | tr '\n' ' ')" "ww ll's f x "
# The top (red), the halves down to rr (x green), then ll alone, ww alone.
check "four runs of the gates in all" "$(( $(gates_run) - G0 ))" 8
check "nothing is left in the line" "$(find "$T.line" "$T.taken" -type f 2>/dev/null | wc -l | tr -d ' ')" 0
quiet "$E/home" drop rr

# 관제 2027-01-03: one that said why it goes before a Mac stood in the line;
# the land that took it had said nothing, and was refused with all it held.
quiet "$E/home" open qm1; commit "$HW/lane-qm1" qm1.txt qm1
quiet "$E/home" open qm2; mkdir -p "$HW/lane-qm2/ios"; commit "$HW/lane-qm2" ios/qm2.swift "let b = 2"
quiet "$E/home" open qm3; commit "$HW/lane-qm3" qm3.txt qm3
sleep 300 & HOLDER=$!
mkdir -p "$T"; echo "$HOLDER" > "$T/pid"; PIDS=()
for name in qm1 qm2 qm3; do
  why=; [ "$name" != qm2 ] || why="the Mac is away tonight"
  ( LANE_APPLE_LATER="$why" out "$E/home" land "$name" > "$E/land_$name.txt" ) & PIDS+=($!)
  for _ in $(seq 1 1200); do grep -qx "$name" "$T.line"/* 2>/dev/null && break; sleep 0.25; done
  sleep 1
done
kill "$HOLDER" 2>/dev/null; rm -rf "$T"; wait "${PIDS[@]}"
O="$(cat "$E"/land_qm*.txt)"
check "🚨a lane that waits for the Mac comes into no other's bundle, and brings none down" \
  "$(went qm1) $(went qm2) $(went qm3) $(grep -c 'this is refusal 10' <<<"$O")" "gone gone gone 0"
has "the others go together" "$O" "come into this land's bundle — qm3"

say "4 A GREEN HALF LANDS AT ONCE, AND A TAKER KILLED LEAVES NO LANE WITH ANOTHER'S COMMITS"
# (관제 12-20, card a-green-half-waits-for-the-whole-search: four lanes of
# eight were green at 04:08 and were to merge two runs of an hour later.)
for n in 1 2 3 4; do quiet "$E/home" open "g$n"; done
for n in 1 2 3; do commit "$HW/lane-g$n" "g$n.txt" "g$n"; done
commit "$HW/lane-g4" breaks.txt "g4 breaks the build"
G0=$(gates_run)
O=$(LANE_TEST_FLUTTER=red_with out "$E/home" land g1 g2 g3 g4)
has "the green half merges before the next run of the gates" "${O%%up to work/g3*}" "merged g1 g2 ->"
has "then the lanes after it, as they are measured" "$O" "merged g3 ->"
has "the red one is refused" "$O" "refused, red — g4"
has "and the land says what became of each" "$O" "landed — g1 g2 g3"
check "the top (red), g1 g2, g3: three runs of the gates in all" "$(( $(gates_run) - G0 ))" 6
check "master holds them in their order" "$(git -C "$E/home" log --format=%s -3 master | tr '\n' ' ')" "g3 g2 g1 "
quiet "$E/home" drop g4
# A land killed outright, or a stopped task, runs no trap: no word is left
# for the lands it took from, and their lanes are left stacked as it laid
# them. k1's own land is the one killed, and its lane is dropped after.
for n in 1 2 3; do quiet "$E/home" open "k$n"; commit "$HW/lane-k$n" "k$n.txt" "k$n"; done
LANE_TEST_SLOW=12 KILL_TAKER=1 in_line k1 k2 k3
K2=$(cat "$E/land_k2.txt"); K3=$(cat "$E/land_k3.txt")
has "a lane the killed land had not landed is back in the line" "$K2" "ended before it was landed — back in the line"
check "master holds none of the killed land's own lane" "$(git -C "$E/home" log --format=%s master | grep -cx k1)" 0
check "nor its file" "$([ -e "$E/home/k1.txt" ] && echo there || echo gone)" gone
has "the first of those left takes the other into its bundle" "$K2" "merged k2 k3 ->"
has "which is told so" "$K3" "merged work/k3 in the bundle of the land that took it"
check "each with its own commit alone" "$(git -C "$E/home" log --format=%s -3 master | tr '\n' ' ')" "k3 k2 g3 "
check "nothing is left in the line" "$(find "$T.line" "$T.taken" -type f 2>/dev/null | wc -l | tr -d ' ')" 0
check "the killed land's lane stays, for its own land or a drop" "$([ -f "$HW/lane-k1/.git" ] && echo there || echo gone)" there
quiet "$E/home" drop k1
# And a lane left so whose session went on: its later commit goes with it,
# the others' do not — landed alone, and though it was gated as it stood.
for n in 1 2; do quiet "$E/home" open "n$n"; commit "$HW/lane-n$n" "n$n.txt" "n$n"; done
( LANE_TEST_SLOW=12 out "$E/home" land n1 n2 > "$E/land_n.txt" ) &
for _ in $(seq 1 1200); do [ "$(git -C "$E/home" log --format=%s -2 work/n2 | tr '\n' ' ')" = "n2 n1 " ] && [ -s "$T/pid" ] && break; sleep 0.25; done
kill -9 "$(cat "$T/pid")"; wait
check "a land killed under its gates leaves its second lane on the first" "$(git -C "$E/home" log --format=%s -2 work/n2 | tr '\n' ' ')" "n2 n1 "
commit "$HW/lane-n2" n2b.txt "n2 again"
quiet "$E/home" gate n2
O=$(out "$E/home" land n2)
has "landed alone, it takes its own commits from where the bundle laid them" "$O" "its own commits alone"
check "and those alone" "$(git -C "$E/home" log --format=%s -3 master | tr '\n' ' ')" "n2 again n2 k3 "
check "nothing is kept of where it lay" "$(git -C "$E/home" for-each-ref refs/lane-below | grep -c 'lane-below/n2$')" 0
quiet "$E/home" drop n1
check "nor of a lane that was dropped" "$(git -C "$E/home" for-each-ref refs/lane-below | grep -cE 'lane-below/(k1|n1|g4)$')" 0
# Gates that cannot run end the land that took the lanes, and together they
# would end each one's after it: those go on alone, as before.
for n in 1 2; do quiet "$E/home" open "u$n"; commit "$HW/lane-u$n" "u$n.txt" "u$n"; done
LANE_TEST_ROOM=blind in_line u1 u2
has "gates that could not run end the land" "$(cat "$E/land_u1.txt")" "the gates could not run on the stack"
has "and the lanes it took wait to land alone" "$(cat "$E/land_u2.txt")" "back in the line, to land alone"
quiet "$E/home" drop u1; quiet "$E/home" drop u2

say "5 THE TURN ENDS BEFORE THE CLEARING: what landed goes once the turn is free, a land still ends with its lanes gone, and a lane written in since stays"
# (관제 2026-12-28, card the-landing-turn-is-held-while-landed-lanes-are-
# cleared: 34 worktrees were deleted under the turn while a land waited.)
C="$E/clearing.txt"
for n in 1 2 3; do quiet "$E/home" open "f$n"; commit "$HW/lane-f$n" "f$n.txt" "f$n"; done
: > "$C"
O=$(LANE_TEST_CLEARING="$C" out "$E/home" land f1 f2 f3)
has "a bundle lands" "$O" "merged f1 f2 f3"
check "and each of its lanes goes with the turn free" "$(tr '\n' ' ' < "$C")" "free free free "
check "none is left as it ends" "$(ls -d "$HW"/lane-f[123] 2>/dev/null | wc -l | tr -d ' ')" 0
for n in 4 5; do quiet "$E/home" open "f$n"; commit "$HW/lane-f$n" "f$n.txt" "f$n"; done
: > "$C"
export LANE_TEST_CLEARING="$C" LANE_TEST_CLEARS_IN=6
in_line_seen() { out "$E/home" land "$1" > "$E/land_$1.txt"; ls -d "$HW/lane-$1" >> "$E/land_$1.txt" 2>/dev/null; }
sleep 300 & HOLDER=$!
mkdir -p "$T"; echo "$HOLDER" > "$T/pid"
for n in 4 5; do
  in_line_seen "f$n" &
  for _ in $(seq 1 1200); do grep -qx "f$n" "$T.line"/* 2>/dev/null && break; sleep 0.25; done
  sleep 1
done
kill "$HOLDER" 2>/dev/null; rm -rf "$T"
wait
unset LANE_TEST_CLEARING LANE_TEST_CLEARS_IN
has "a land whose lane another one took is told it landed" "$(cat "$E/land_f5.txt")" "merged work/f5 in the bundle of the land that took it"
lacks "and ends once its worktree is gone" "$(cat "$E/land_f5.txt")" "lane-f5"
for n in 6 7; do quiet "$E/home" open "f$n"; commit "$HW/lane-f$n" "f$n.txt" "f$n"; done
O=$(LANE_TEST_CLEARING="$C" LANE_TEST_WRITES_IN="$HW/lane-f7/more.txt" out "$E/home" land f6 f7)
has "a lane written in after it landed is said to stay" "$O" "work/f7 was written in after it landed"
check "and what was written is there" "$(cat "$HW/lane-f7/more.txt" 2>/dev/null)" "typed after it landed"
check "the other one went" "$(ls -d "$HW/lane-f6" 2>/dev/null | wc -l | tr -d ' ')" 0
has "and the land says both landed" "$O" "landed — f6 f7"
rm -f "$HW/lane-f7/more.txt"; quiet "$E/home" drop f7
quiet "$E/away" sync
for n in pair1 pair2; do
  quiet "$E/away" open "$n"; commit "$AW/lane-surface11-$n" "$n.txt" "$n"
  quiet "$E/away" send "$n"; quiet "$E/home" receive "surface11/$n"
done
commit "$AW/lane-surface11-pair1" pair1b.txt "a fix sent in the race"
PAIR=$(git -C "$AW/lane-surface11-pair1" rev-parse HEAD)
P0=$(grep -c ' push .*--delete' "$LANE_TEST_LOG.mirror")
O=$(LANE_TEST_SEND_AGAIN="sent/surface11/pair1 $AW/lane-surface11-pair1" out "$E/home" land surface11/pair1 surface11/pair2)
check "the lanes a bundle landed leave the mirror in one call" "$(( $(grep -c ' push .*--delete' "$LANE_TEST_LOG.mirror") - P0 ))" 1
check "one sent again in the race stays" "$(git -C "$E/mirror.git" rev-parse -q --verify sent/surface11/pair1)" "$PAIR"
lacks "and holds the other back from nothing" "$(mirror_heads)" "sent/surface11/pair2"

say "6 THE HOLD: while the trunk stands still nothing lands but the lanes named, and a land under way stops before its merge"
# (관제 2026-12-29, card a-landing-can-begin-while-master-stands-still.)
for n in 1 2 3 4 5; do quiet "$E/home" open "h$n"; commit "$HW/lane-h$n" "h$n.txt" "h$n"; done
has "with no hold it says so" "$(out "$E/home" hold)" "nothing holds master"
O=$(out "$E/home" hold "the round of 05:00 builds it" h2)
has "a hold says why" "$O" "stands still — "
has "and whom it lets through" "$O" "let through — h2"
M=$(git -C "$E/home" rev-parse master); G0=$(gates_run)
O=$(out "$E/home" land h1)
has "a land that comes is refused" "$O" "this is refusal 9"
has "told why" "$O" "the round of 05:00 builds it"
has "with exit 1" "$O" "[exit 1]"
check "before any gate" "$(( $(gates_run) - G0 ))" 0
O=$(out "$E/home" land h1 h2)
has "as is a bundle holding one that is held, which it names" "$O" "Not landed: h1. "
check "and master did not move" "$(git -C "$E/home" rev-parse master)" "$M"
has "the lane named lands" "$(out "$E/home" land h2)" "merged work/h2 ->"
has "an away machine puts none" "$(out "$E/away" hold "why")" "on the trunk's machine"
has "a hold without why is refused" "$(out "$E/home" hold "")" "hold needs why"
has "and the one that stood stands" "$(out "$E/home" hold)" "the round of 05:00 builds it"
has "lifted, it is gone" "$(out "$E/home" unhold)" "nothing holds master"
# held_midway <lane>…: a land whose gates run as the hold is put.
held_midway() {
  local g0; g0=$(gates_run)
  ( LANE_TEST_SLOW=8 out "$E/home" land "$@" > "$E/land_held.txt" ) &
  for _ in $(seq 1 1200); do [ "$(gates_run)" -gt "$g0" ] && break; sleep 0.25; done
  quiet "$E/home" hold "put under the gates"; wait $!
}
M=$(git -C "$E/home" rev-parse master)
held_midway h1
has "a hold put while the gates ran stops the land before it merges" "$(cat "$E/land_held.txt")" "put under the gates"
check "and master did not move" "$(git -C "$E/home" rev-parse master)" "$M"
check "and the lane stays" "$([ -f "$HW/lane-h1/.git" ] && echo there || echo gone)" there
quiet "$E/home" unhold
held_midway h1 h3
has "a bundle too" "$(cat "$E/land_held.txt")" "Not landed: h1 h3."
check "and master did not move" "$(git -C "$E/home" rev-parse master)" "$M"
quiet "$E/home" unhold
# Two wait in the line as the hold is put; the one let through has the turn
# first and leaves the other to its own land.
sleep 300 & HOLDER=$!
mkdir -p "$T"; echo "$HOLDER" > "$T/pid"
PIDS=()
for n in 4 5; do
  ( out "$E/home" land "h$n" > "$E/land_h$n.txt" ) & PIDS+=($!)
  for _ in $(seq 1 1200); do grep -qx "h$n" "$T.line"/* 2>/dev/null && break; sleep 0.25; done
  sleep 1
done
quiet "$E/home" hold "put over the line" h4
kill "$HOLDER" 2>/dev/null; rm -rf "$T"
wait "${PIDS[@]}"
has "the lane let through lands from the line" "$(cat "$E/land_h4.txt")" "merged work/h4 ->"
lacks "and takes no lane that is held" "$(cat "$E/land_h4.txt")" "come into this land's bundle"
has "which is refused once it has the turn" "$(cat "$E/land_h5.txt")" "put over the line"
check "nothing is left in the line" "$(find "$T.line" "$T.taken" -type f 2>/dev/null | wc -l | tr -d ' ')" 0
quiet "$E/home" unhold
has "and lifted, the rest land" "$(out "$E/home" land h1 h3 h5)" "merged h1 h3 h5 ->"

say "CARRY: commits master holds go onto release/<version> — picked in master's order, measured, then the branch moves and is pushed"
git init -q --bare "$E/origin.git"
git -C "$E/home" remote add origin "$E/origin.git"
RW="$HW/lane-release-1.0"
CUT=$(git -C "$E/home" rev-parse master)
git -C "$E/home" branch release/1.0 master
git -C "$E/home" push -q origin release/1.0 2>/dev/null
commit "$E/home" fix1.txt "fix one"; F1=$(git -C "$E/home" rev-parse HEAD)
commit "$E/home" other.txt "other work"; OTHER=$(git -C "$E/home" rev-parse HEAD)
commit "$E/home" fix2.txt "fix two"; F2=$(git -C "$E/home" rev-parse HEAD)
rm -rf "$E/home/.dart_tool/hooks_runner"
O=$(out "$E/home" carry 1.0 "$F2" "$F1")
has "a trunk with no hook download refuses the carry, as it refuses a lane" "$O" "the trunk holds no library fetched by the build hook"
check "and the branch did not move" "$(git -C "$E/home" rev-parse release/1.0)" "$CUT"
check "and the worktree is back on it" "$(git -C "$RW" rev-parse HEAD)" "$CUT"
mkdir -p "$E/home/.dart_tool/hooks_runner/shared/pdfium_dart/build/chromium_1" \
  "$E/home/.dart_tool/hooks_runner/shared/sqlite3/build/download-1"
: > "$LANE_TEST_LOG"; : > "$LANE_TEST_LOG.affected"
O=$(out "$E/home" carry 1.0 "$F2" "$F1")
check "the worktree that refusal left is furnished by the next carry" "$(ls "$RW/.dart_tool/hooks_runner/shared" 2>/dev/null | tr '\n' ' ')" "pdfium_dart sqlite3 "
has "a carry of two fixes ends well" "$O" "[exit 0]"
has "and says it pushed" "$O" "pushed release/1.0 to origin"
check "the fixes are on the branch, in master's order" "$(git -C "$E/home" log --format=%s "$CUT..release/1.0" | tr '\n' '|')" "fix two|fix one|"
check "and nothing else master holds" "$(git -C "$E/home" show release/1.0:other.txt 2>/dev/null || echo absent)" absent
has "each says where it came from (-x)" "$(git -C "$E/home" log -1 --format=%b release/1.0)" "cherry picked from commit $F2"
check "origin has the branch as it moved here" "$(git -C "$E/origin.git" rev-parse release/1.0)" "$(git -C "$E/home" rev-parse release/1.0)"
has "the tests near them ran from the branch as it was" "$(cat "$LANE_TEST_LOG.affected")" "lane-release-1.0 --base $CUT"
check "and the land's gates ran, once each" "$(gates_run)" 2
check "master did not move" "$(git -C "$E/home" rev-parse master)" "$F2"
check "the worktree stands on the branch, detached" "$(git -C "$RW" rev-parse HEAD)/$(git -C "$RW" symbolic-ref -q HEAD || echo detached)" "$(git -C "$E/home" rev-parse release/1.0)/detached"

say "CARRY refuses what master does not hold, what is there already, and merges — before it picks"
BR=$(git -C "$E/home" rev-parse release/1.0)
git -C "$E/home" checkout -q -b side master
commit "$E/home" side.txt "side only"; SIDE=$(git -C "$E/home" rev-parse HEAD)
git -C "$E/home" checkout -q master
O=$(out "$E/home" carry 1.0 "$SIDE")
has "a commit master does not hold is refused" "$O" "is not on master — land it there first"
has "with exit 1" "$O" "[exit 1]"
O=$(out "$E/home" carry 1.0 "$F1")
has "a commit carried before is refused" "$O" "carried before"
O=$(out "$E/home" carry 1.0 "$CUT")
has "a commit the branch was cut with is refused" "$O" "it was there when the branch was cut"
git -C "$E/home" merge -q --no-ff -m "merge side" side 2>/dev/null; MERGE=$(git -C "$E/home" rev-parse HEAD)
O=$(out "$E/home" carry 1.0 "$MERGE")
has "a merge is refused" "$O" "is a merge — name the commits it brought"
O=$(out "$E/home" carry 9.9 "$F1")
has "a branch nobody cut is refused" "$O" "no release/9.9 here or on origin"
O=$(out "$E/home" carry "../x" "$F1")
has "a version that is no name is refused" "$O" "not a version"
O=$(out "$E/away" carry 1.0 "$F1")
has "an away machine carries nothing" "$O" "carry runs on the trunk's machine"
check "and none of it moved the branch" "$(git -C "$E/home" rev-parse release/1.0)" "$BR"

say "CARRY stops at a conflict, a red near test and a red gate — the branch stays, the worktree goes back"
echo base > "$E/home/c.txt"; git -C "$E/home" add c.txt; git -C "$E/home" commit -q -m "c base"; CB=$(git -C "$E/home" rev-parse HEAD)
commit "$E/home" c.txt "c two"
commit "$E/home" c.txt "c three"; C3=$(git -C "$E/home" rev-parse HEAD)
O=$(out "$E/home" carry 1.0 "$C3")
has "a pick that conflicts stops" "$O" "CONFLICT picking ${C3:0:10}"
has "and says nothing moved" "$O" "Nothing moved: release/1.0 is still ${BR:0:10}"
check "the branch did not move" "$(git -C "$E/home" rev-parse release/1.0)" "$BR"
check "the worktree is back on it, clean, no pick in progress" "$(git -C "$RW" rev-parse HEAD) $(git -C "$RW" status --short | wc -l | tr -d ' ') $(git -C "$RW" rev-parse -q --verify CHERRY_PICK_HEAD || echo none)" "$BR 0 none"
commit "$E/home" fix3.txt "fix three"; F3=$(git -C "$E/home" rev-parse HEAD)
O=$(LANE_TEST_AFFECTED=red out "$E/home" carry 1.0 "$F3")
has "a red near test stops it" "$O" "the tests near the carried commits are red"
check "the branch did not move" "$(git -C "$E/home" rev-parse release/1.0)" "$BR"
check "nor origin's" "$(git -C "$E/origin.git" rev-parse release/1.0)" "$BR"
check "and the worktree is back on it" "$(git -C "$RW" rev-parse HEAD)" "$BR"
O=$(LANE_TEST_FLUTTER=red out "$E/home" carry 1.0 "$F3")
has "a red gate stops it" "$O" "analyze is not clean"
check "the branch did not move" "$(git -C "$E/home" rev-parse release/1.0)" "$BR"
check "and the worktree is back on it" "$(git -C "$RW" rev-parse HEAD)" "$BR"
O=$(LANE_TEST_FLUTTER=edit out "$E/home" carry 1.0 "$F3")
has "an edit made while the gates ran stops it (refusal 7)" "$O" "was edited while its gates ran"
check "the branch did not move" "$(git -C "$E/home" rev-parse release/1.0)" "$BR"
has "and the edit is kept — nothing resets it away" "$(git -C "$RW" status --short)" "a.txt"
git -C "$RW" checkout -q -- a.txt

say "CARRY --wide checks the branch from where it was cut"
: > "$LANE_TEST_LOG.affected"
O=$(out "$E/home" carry 1.0 --wide)
has "it runs the wide selection from the cut" "$(cat "$LANE_TEST_LOG.affected")" "lane-release-1.0 --wide --base $CUT"
has "and says the branch is green" "$O" "release/1.0 is green wide"
git -C "$E/home" branch release/2.0 master
: > "$LANE_TEST_LOG.affected"
O=$(out "$E/home" carry 2.0 --wide)
has "a branch nothing was carried onto runs nothing" "$O" "nothing was carried onto release/2.0 since it was cut"
check "and asks no test" "$(wc -l < "$LANE_TEST_LOG.affected" | tr -d ' ')" 0

echo
echo "== $FAILS failed"
exit "$FAILS"
