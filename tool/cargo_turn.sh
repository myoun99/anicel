#!/bin/bash
# THE SHARED TARGET'S TURN — one cargo at a time builds into the trunk's
# target folder, and keeps it from its build to its last test.
#
#   bash tool/cargo_turn.sh [--folder hook | --folder <path>] <cargo arguments…>
#   bash tool/cargo_turn.sh [--folder hook] --hold <pid>
#   bash tool/cargo_turn.sh [--folder hook] --where
#   bash tool/cargo_turn.sh --landing <gate|debug|release> <commit> <cargo arguments…>
#
# cargo, run where it is called from, with the trunk's
# packages/gpu_engine/rust/target as its target folder and no incremental
# cache, once no other cargo holds it; its exit code is cargo's.
#
# `--hold <pid>` runs no cargo: once the turn is its, it says that folder on
# its first line and keeps the turn until what it reads ends. It is for a
# caller — process <pid>, as its system numbers it — that runs its cargo
# itself and keeps the turn past it: the engine's build hook
# (packages/gpu_engine/hook/build.dart), which copies its library out of
# the folder before another cargo may build there again (관제 ·
# 브러시/렌더링 2026-11-07, connection-round-checklist (나) ⓑ).
#
# `--where` takes no turn and runs no cargo: it says the folder as `--hold`
# does, for the hook to look there for what another checkout built from the
# same files before it asks for the turn (hook/shared_copies.dart).
#
# Every cargo run here has a ceiling, counted from the moment the turn is
# its — the wait for the turn is not counted: 45 minutes (A HUNG RUN GIVES
# THE TURN BACK, below, says why), or CARGO_TURN_LIMIT=<seconds>. Past it,
# cargo and what it started (a test binary) are ended, the turn goes back,
# and the exit code is 124, as `timeout`'s. Interrupted or stopped, it ends
# them too. A hold has the same ceiling: past it, what its caller started
# besides the hold — the build, a cargo under rustup — is ended (THE
# HOOK'S OWN CARGO, below). The turn says its ceiling in what a waiter
# reads: «at most <seconds> s».
#
# A `test` is two cargos in one turn, each with that ceiling: the build
# (`--no-run`), and then what it was asked, which finds all built. ↩️One
# ceiling was over both till 2027-01-01 (card the-engine-tests-limit-counts-
# their-build-too): on 12-30 the engine's debug tests were cut at 45 minutes
# with 2,264 passed, none red and more passing — 14 of the 45 had gone to a
# build beside the machine's other runs. A build cargo refuses, or that does
# not compile, is the run's answer, and no test is asked.
#
# `--folder hook` is the build hook's folder of its own,
# packages/gpu_engine/rust/target-hook, with a turn of its own — the same
# law on a second folder (관제 2026-11-08 00:24, connection-round-checklist
# 00:21): under the crate folder's turn a lane's first test waited for a
# gate's whole run (445 s against 19 s), and the hook's release build,
# for a target named on its command line, shares the gate's host build
# scripts there — after a gate the hook built 14 of them and 30 crates
# again (45 s). Apart, neither builds a file of the other's.
#
# `--folder <path>` — a word with a / in it — is a folder of the caller's
# own: what is only a shared folder's stays behind (the floor under its
# builds, the emptying, the word against an incremental cache), and the
# rest is one law: Idle, the machine's window, the ceiling, and a turn that
# stands in that folder and keeps nobody else waiting. 🚨It is how a cargo
# with a folder of its own runs here (card an-engine-test-waits-30-s-for-
# the-adapters-under-load): till 2026-12-27 it was let past this script,
# and on the Surface one ran at Normal beside the machine's Idle engine
# tests, which starved — an adapter 30 s in coming, at 05:22 that day.
#
# 🆕THE LANDING HAS ITS OWN PLACE (관제 2027-01-01, card bundles-leave-by-
# the-clock, for 유저's 「착지때문에 계속 병목발생하고있으니까 … 극한까지
# 개선하고싶은데」). `--landing` runs cargo on the engine at <commit> in a
# checkout at ONE path, with a target folder nobody else builds in: in the
# folder that `landing_place` in the machine's folder names,
# <profile>/checkout and <profile>/target. 🔬Every checkout builds its own
# copy of the workspace's crates into the shared folder (QA_CHECKOUT, below
# — it is right to: cargo takes another checkout's build for fresh by its
# file times), so a land from a new lane built all of them again, and waited
# for the lanes' cargo first. From one path, what a land did not change is
# what the land before it built. gate and release are two places: what is
# asked after a landing may stand beside the next one's.
# The checkout is moved once the turn is this run's — another's tests read
# those files till then.
#
# WHY (관제 2026-11-06, native-memory-safety): the trunk and every lane
# build the GPU engine's workspace into that one folder — wgpu is minutes
# cold, and the folder was 14 GB that day (47 GB on 2026-11-07), so one per
# checkout does not fit on this machine's C: (lane.sh, refusal 8). Cargo
# gives a workspace crate's build the same name in every checkout, and each
# checkout builds its own
# (QA_CHECKOUT, src/kernels/shared/one_checkout.rs) — so a second
# checkout's cargo REPLACES the first's builds while the first still runs:
# a land's release doc-tests failed twice with `E0463 can't find crate for
# media` when another checkout built `compress` and `media` again under it
# (타임라인/콘티, 14:56:40). Cargo's own lock is let go before the tests
# that read those builds. "Run no cargo there while a gate runs" was a
# rule written down, and it was not enough; this is the turn instead.
# ⚠️BUT NOT EVERY CRATE (measured 2026-11-14, card
# the-shared-crate-target-never-shrinks-itself): a path dependency outside
# the workspace's root — sdk/fx/anicel-fx — is named by its whole path, so
# it and every crate built on it (fx_plugin, gpu_engine_core and its test
# binaries) get a name of their own in each checkout and replace nobody's:
# the hook folder held 160 builds of each, the newest 60 from 60 checkouts.
# ↩️It was the only one, and went with the spec 1 fx host (fx-plugin-sdk-
# publish, 2026-12-02). ⛔So a crate the engine builds stays inside the
# workspace's root: one outside names the engine anew in every checkout.
#
# ⛔EVERY CARGO THAT BUILDS INTO THAT FOLDER TAKES IT: the land's crate gate
# (lane.sh, cmd_crate), the engine's build hook (`--hold`) and every
# hand-run one alike — a session's Bash or PowerShell call
# that would build there any other way is refused before it runs
# (session_hooks/guard_shared_target.sh). A cargo whose target folder is
# elsewhere shares nothing, and waits for no turn of these — it names that
# folder here (`--folder <path>`), and the guard holds it to that. ↩️A
# lane's own default `target` was let through as one too, till a lane
# built 3.4 GB of it on C: (2026-12-14): every checkout builds here, which
# is this turn's WHY.
#
# ⛔NO INCREMENTAL CACHE IN A SHARED FOLDER (관제 2026-11-08 01:10,
# connection-round-checklist 01:06): cargo keeps one per crate and checkout
# and never removes one — 22 of the crate folder's 59 GB, 15 GB of it
# written on 2026-11-07 alone, with C: at 95 %. Off, a checkout's first
# build is 6–8 s faster (22–26 s against 30–33 s) and a rebuild after one
# line of the engine 6 s slower (10 s against 4 s); the disk decided. It is
# set here and not in Cargo.toml's [profile.dev], which would take it from a
# cargo with a folder of its own too. Were it back on, the old session
# folders would be what to sweep.
#
# ⚠️A holder that was killed leaves its turn behind. It is taken over when
# the process that held it is gone, or when it is older than any cargo run
# takes — the land's turn (lane.sh, land_turn) is kept the same way.
#
# 🚨FIRST COME, FIRST SERVED (card
# a-batch-is-cut-silent-while-it-waits-for-the-hook-turn, 2026-11-14): a
# waiter takes the turn only when its ticket is the oldest of a waiter that
# lives. With every waiter trying the folder every 5 s, the one that tried
# first after a holder let go took it — at 00:20 that day a hook that came
# at 00:11:56 took the hook folder's turn before two waiting since 00:05:24
# and 00:07:12, and the later one's batch was cut by 15 minutes of silence
# (tool/affected_tests.dart, kSilentBatch) before a test of it had run. A
# killed waiter's ticket goes when the next waiter finds its process gone.
#
# 🚨A FLOOR UNDER EVERY FOLDER OF BUILDS: before a holder gives the turn
# back, each crate keeps its last 3 builds in every folder of builds of the
# shared target, and the rest goes — tool/build_floor.sh says what it is
# and why (it lays the same floor on the folder CI keeps).
#
# 🗣️A DRIVE UNDER 15 GB EMPTIES THE CRATE FOLDER (유저 2026-12-18, card
# the-main-pc-c-drive-keeps-filling-up-Q12 「둘 다」, the answer that took
# the floor from eight to three): when a
# cargo takes the crate folder's turn and the drive it is on has less than
# 15 GB free, the folder goes whole before the run, which builds it from
# cold — what was done by hand on 11-08, 11-12 and 11-14, as a cargo clean.
# ⛔Not the hook's, as the answer said: its copies are what lets a
# checkout's `flutter` take the engine with no cargo at all
# (hook/shared_copies.dart), and a cold hook folder is paid inside a test
# batch, under its silence ceiling. CARGO_TURN_CLEAN_UNDER_GB=<GB> sets the
# number — 0 never empties it.
#
# 🪟THE MACHINE'S MEASUREMENT WINDOW (card a-quiet-window-drains-in-minutes,
# 2026-11-17 — tool/measure_window.dart says what it is): while it is open
# a cargo does not take the turn, and one that holds it runs to its end. A
# cargo that waits for it holds NO PLACE in the line meanwhile — so a hook
# behind it is not held back — and stands at the line's end once it
# closes. ⛔NOT `--hold`: the engine's build hook builds inside a `flutter`
# command already under way, and a batch that runs has to be able to end.
# ⚠️No `set -u`: the Mac's bash 3.2 calls an empty "$@" unbound.

TOOL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$TOOL_DIR/machine_folder.sh"
. "$TOOL_DIR/nap.sh"
. "$TOOL_DIR/measure_window.sh"
. "$TOOL_DIR/at_idle.sh"
FLOOR_WHO=cargo_turn
. "$TOOL_DIR/build_floor.sh"
. "$TOOL_DIR/whole_run.sh"
COMMON="$(git -C "$TOOL_DIR" rev-parse --path-format=absolute --git-common-dir)" || {
  echo "cargo_turn: $TOOL_DIR is not in a git checkout" >&2
  exit 2
}
TRUNK_ROOT="$(cd "$COMMON/.." && pwd)"
FOLDER=crate
OWN=
LANDING=
if [ "$1" = --folder ]; then
  FOLDER="$2"
  shift 2
elif [ "$1" = --landing ]; then
  case "$2" in
    gate | debug | release) LANDING="$(landing_place)/$2" COMMIT="$3" ;;
    *) echo "cargo_turn: --landing takes gate, debug or release, and a commit" >&2; exit 2 ;;
  esac
  [ "$LANDING" != "/$2" ] || {
    echo "cargo_turn: this machine names no place for its landings" \
      "($MACHINE_FOLDER/landing_place)" >&2
    exit 2
  }
  git -C "$TRUNK_ROOT" cat-file -e "$COMMIT^{commit}" 2>/dev/null || {
    echo "cargo_turn: no commit $COMMIT to land" >&2
    exit 2
  }
  FOLDER=landing
  shift 3
fi
# The engine's whole tests, asked by hand from a lane, want a reason.
case " $* " in
  *" test "*"--workspace "* | *" test "*"--all "*)
    whole_run_allowed "엔진 시험 전체 — cargo $*" || exit 2 ;;
esac
case "$FOLDER" in
  crate)
    SHARED_TARGET="$TRUNK_ROOT/packages/gpu_engine/rust/target"
    TURN="$COMMON/cargo-target.turn"
    ;;
  hook)
    SHARED_TARGET="$TRUNK_ROOT/packages/gpu_engine/rust/target-hook"
    TURN="$COMMON/cargo-target-hook.turn"
    ;;
  landing)
    SHARED_TARGET="$LANDING/target"
    TURN="$LANDING/target.turn"
    mkdir -p "$LANDING" || exit 2
    ;;
  */*)
    OWN=1
    mkdir -p "$FOLDER" || exit 2
    SHARED_TARGET="$FOLDER"
    TURN="$FOLDER/.turn"
    ;;
  *)
    echo "cargo_turn: no shared target is named '$FOLDER' (crate, hook)," \
      "and a folder of your own has a / in it" >&2
    exit 2
    ;;
esac
# Longer than a cold debug and release build with every test after it.
STALE_MINUTES=120
# The free GB under which the crate folder goes whole (the head: A DRIVE
# UNDER 15 GB).
CLEAN_UNDER_GB="${CARGO_TURN_CLEAN_UNDER_GB:-15}"

say_folder() {
  mkdir -p "$SHARED_TARGET"
  # The caller may be no bash: on Windows, the folder as Windows writes it.
  (cd "$SHARED_TARGET" && { pwd -W 2>/dev/null || pwd; })
}
if [ "$1" = --where ]; then
  say_folder
  exit 0
fi
CALLER=
if [ "$1" = --hold ]; then
  CALLER="$2"
  case "$CALLER" in
    '' | *[!0-9]*)
      echo "cargo_turn: --hold names the process that builds — --hold <pid>" >&2
      exit 2
      ;;
  esac
fi

LINE="$TURN.line"
mkdir -p "$LINE"
# 🗣️THE BUILD STANDS FIRST (유저 10-22, tests-crowd-the-machine-Q18 「빌드는
# 애초에 대기열 끝에 안 서고 제일 앞으로 끼워넣게」; tool/release_build.sh
# says why): a waiter from a checkout where a release build runs — its mark,
# younger than three hours — takes a ticket that sorts before every other,
# `0-<time>-<pid>`, so it is next after the holder. The holder is never cut
# short. ⚠️TWO READERS of the mark: this and tool/test_queue.dart
# (kReleaseBuildMark · kReleaseBuildMarkLasts) — change both or neither.
CHECKOUT="$(cd "$TOOL_DIR/.." && pwd)"
take_ticket() {
  local first=
  [ -n "$(find "$CHECKOUT/build/.release-build" -mmin -180 2>/dev/null)" ] \
    && first=0-
  TICKET="$first$(date +%s)-$$"
  : >"$LINE/$TICKET"
}
take_ticket
# Single quotes: the ticket is taken again after a measurement window.
trap 'rm -f "$LINE/$TICKET"' EXIT

# Whether this run waits for the machine's measurement window
# (tool/measure_window.sh): every cargo but the hook's, while it is open.
HOLD=
[ "$1" = --hold ] && HOLD=1
in_the_window() { [ -z "$HOLD" ] && window_is_open; }

# The oldest ticket in the line at $1 of a waiter that lives → $FIRST; a dead
# waiter's goes.
# ⚠️TWO PLACES, NOT THREE: tool/lane.sh keeps the same line for the land's
# turn (2026-11-14) — change both or neither.
first_in_line() {
  local ticket
  FIRST=
  # The shell lists them in order itself, and lists the pattern where there
  # is none.
  for ticket in "$1"/*; do
    [ -e "$ticket" ] || continue
    ticket="${ticket##*/}"
    if kill -0 "${ticket##*-}" 2>/dev/null; then
      FIRST="$ticket"
      return 0
    fi
    rm -f "$1/$ticket"
  done
}

floor_shared_target() { [ -n "$OWN" ] || floor_target "$SHARED_TARGET"; }

# The GB free on the drive that holds $1, whole.
free_gb() {
  df -Pk "$1" 2>/dev/null | awk 'NR == 2 { printf "%d", $4 / 1048576 }'
}

# Empties the crate folder when its drive has less than CLEAN_UNDER_GB free,
# and says so.
empty_a_crowded_crate_folder() {
  local free
  [ "$FOLDER" = crate ] && [ "$CLEAN_UNDER_GB" -gt 0 ] \
    && [ -d "$SHARED_TARGET" ] || return 0
  free="$(free_gb "$SHARED_TARGET")"
  [ -n "$free" ] && [ "$free" -lt "$CLEAN_UNDER_GB" ] || return 0
  rm -rf "$SHARED_TARGET"
  echo "cargo_turn: the drive had $free GB free, under $CLEAN_UNDER_GB —" \
    "the crate folder is emptied ($(free_gb "${SHARED_TARGET%/*}") GB free" \
    "now), and this run builds it from cold" >&2
}

# Whether the turn is this run's now. A turn that stands is not asked for.
takes_the_turn() {
  first_in_line "$LINE"
  [ "$FIRST" = "$TICKET" ] && ! in_the_window && [ ! -d "$TURN" ] \
    && mkdir "$TURN" 2>/dev/null
}

told=
waited=
# 🚨A ROUND STARTS NO PROGRAM (tool/nap.sh): a turn's age, which only `find`
# can tell, and the sign of life for a land are once a minute's.
until takes_the_turn; do
  minute=
  a_minute_round 5 && minute=1
  if in_the_window; then
    # Out of the line while the window is open, so that no hook behind this
    # run is held back by it; back in at the line's end once it closes.
    [ ! -f "$LINE/$TICKET" ] || rm -f "$LINE/$TICKET"
    [ -n "$waited" ] || echo "cargo_turn: $(window_words)" >&2
    waited=1
  else
    if [ ! -f "$LINE/$TICKET" ]; then
      take_ticket
      waited=
      continue
    fi
    holder=
    { read -r holder <"$TURN/pid"; } 2>/dev/null
    if { [ -n "$holder" ] && ! kill -0 "$holder" 2>/dev/null; } \
      || { [ -n "$minute" ] \
        && [ -n "$(find "$TURN" -maxdepth 0 -mmin +$STALE_MINUTES 2>/dev/null)" ]; }; then
      rm -rf "$TURN"
      continue
    fi
    if [ -z "$told" ]; then
      echo "cargo_turn: the target folder is held ($(cat "$TURN/what" 2>/dev/null || echo 'by the line before this run')) — waiting" >&2
      told=1
    fi
  fi
  # A land that waits here is alive: its turn is not one to take over
  # (lane.sh, still_landing).
  [ -z "$LANE_LAND_TURN" ] || [ -z "$minute" ] || touch -c "$LANE_LAND_TURN"
  nap 5
done
# 🆕A HUNG RUN GIVES THE TURN BACK (관제 2026-12-15, card a-hung-crate-
# test-holds-the-landing-turn-for-everyone): a land's crate tests hung at
# CPU 0 from 15:11, holding this turn and the land's, and eight lanes waited
# until 15:48, when a person found it. The land's gate was given a ceiling
# first; at 20:48 the same day a session's own run of the composite kernel
# tests hung at CPU 0 the same way, holding this turn while a land's release
# tests waited behind it. So the ceiling is the turn's, whoever calls —
# ⛔not a waiter judging the holder (CPU, a silent log: stand-ins for a
# hang). The number, measured over the cargo logs this machine kept
# (.claude/lane-logs, 11-09~12-11): a compile at most 687 s (median 54 s,
# 964 runs), gpu_engine_core's whole run at most 928 s (median 254 s, 34
# runs), the other crates seconds — the land's workspace run, the longest
# one cargo here makes, about 28 minutes at worst, 6 at the median. 45 is
# half again the worst and seven medians. A caller whose run is longer says
# so (CARGO_TURN_LIMIT). The hook's builds are shorter still: on GitHub's
# Mac the whole `flutter build macos` took 10 minutes (run 49313824263),
# the debug app's 7 (run 49283132609).
LIMIT="${CARGO_TURN_LIMIT:-$((45 * 60))}"
rm -f "$LINE/$TICKET"
echo "$$" >"$TURN/pid"
echo "$(pwd) · cargo $* · at most $LIMIT s" >"$TURN/what"
# shellcheck disable=SC2064
trap "floor_shared_target; rm -rf '$TURN'" EXIT
[ -z "$told" ] || echo "cargo_turn: the target folder is this run's now" >&2
empty_a_crowded_crate_folder

# The landing's checkout, at the commit this run was given: made the first
# time, and moved after. ⚠️Its files keep the times of what did not change,
# which is what cargo builds again by. What a run left uncommitted there is
# nobody's.
lay_the_landing() {
  local at="$LANDING/checkout"
  if git -C "$at" rev-parse --show-toplevel >/dev/null 2>&1 && [ -e "$at/.git" ]; then
    # A file whose time alone moved is the commit's: looked at again first,
    # or the checkout writes it anew.
    git -C "$at" update-index -q --refresh
    git -C "$at" checkout -q --force --detach "$COMMIT"
  else
    rm -rf "$at"
    git -C "$TRUNK_ROOT" worktree prune
    git -C "$TRUNK_ROOT" worktree add -q --detach "$at" "$COMMIT"
  fi >/dev/null 2>&1
  [ "$(git -C "$at" rev-parse HEAD 2>/dev/null)" = "$(git -C "$TRUNK_ROOT" rev-parse "$COMMIT^{commit}")" ] || {
    echo "cargo_turn: the landing's checkout at $at could not be laid at $COMMIT" >&2
    exit 2
  }
  cd "$at/packages/gpu_engine/rust" || exit 2
}
[ -z "$LANDING" ] || lay_the_landing

# Ends process [1] and every process it started, deepest first. Killing a
# process ends none of its children — a test binary would run on, holding
# the GPU and the target folder. Git Bash keeps who started whom in
# /proc/<pid>/ppid; what a native program started itself (cargo's test
# binary) is in Windows' own tree, which taskkill /T ends by the Windows
# pid. ↩️taskkill /T alone left the stand-in's child running (measured
# 2026-12-15, tool/cargo_turn_test.sh 13). pkill -P is for a system with
# neither.
# Stopped first, so it starts nothing more while its children are read and
# ended. ↩️Ended last, it went on starting them all the while: a stand-in
# starting one each tenth of a second left 54 to 58 running in each of five
# tries, none once stopped first — and lane_test's hung stand-in, slow under
# load to start its sleep, started it after the walk, 3 of 24 runs four side
# by side (2026-12-17, card the-hung-cargo-check-goes-red-under-load). A
# child it started is found only while it stands: Git Bash gives the child
# of a gone parent to init. A Windows program is not stopped — Git Bash
# cannot, and says so on its error stream — and starts no Git Bash child.
# (tool/process_tree.dart cuts a tree from one look, its top first, and
# lets what starts between them go: a batch cut for its silence starts
# none.)
end_tree() {
  local pid=$1 kid win
  if [ ! -e "/proc/$pid/winpid" ] ||
      grep -qE 'msys-2\.0\.dll|cygwin1\.dll' "/proc/$pid/maps" 2>/dev/null; then
    kill -STOP "$pid" 2>/dev/null
  fi
  for kid in $(grep -lx "$pid" /proc/[0-9]*/ppid 2>/dev/null | cut -d/ -f3); do
    end_tree "$kid"
  done
  pkill -KILL -P "$pid" 2>/dev/null
  win="$(cat "/proc/$pid/winpid" 2>/dev/null || true)"
  [ -z "$win" ] || taskkill //F //T //PID "$win" >/dev/null 2>&1
  kill -KILL "$pid" 2>/dev/null
}

# 🆕THE HOOK'S OWN CARGO (관제 2026-12-16, card the-build-hook-s-own-cargo-
# has-no-ceiling): the hook holds its folder's turn while it builds, and
# RustBuilder starts that cargo itself — `rustup run <toolchain> cargo
# build`, a process of the hook's, not of this script's. Hung, it held the
# turn as long as the hook lived, and past STALE_MINUTES a waiter took the
# turn for stale and built beside it. So past the ceiling a hold ends what
# its caller started besides the hold — every child of the caller but the
# one this hold runs under (on Windows Git's bin/bash.exe is a launcher
# between them), each with what it started. Who started whom is the
# system's own table: Git Bash knows no native program's parent (`ps -W`
# says 0), so on Windows PowerShell reads it, with when each process
# began. 🚨A parent that is gone leaves its pid to the next process —
# Win32_Process's page says its ParentProcessId may name a reused one, and
# to tell by CreationDate — so a
# process born before the caller is no child of it, whatever its table
# line says: ⛔never a taskkill /T of an old tree (the user's Explorer is
# one whose parent is gone). 2.3 s, measured 2026-12-16 in the
# environment a hook is given; past the ceiling only.
process_table() {
  if [ -e "/proc/$$/winpid" ]; then
    powershell.exe -NoProfile -NonInteractive -Command 'Get-CimInstance Win32_Process | ForEach-Object { "{0} {1} {2}" -f $_.ProcessId, $_.ParentProcessId, [long]($_.CreationDate.Ticks / 10000) }' \
      | tr -d '\r'
  else
    ps -A -o pid= -o ppid= | awk '{ print $1, $2, 0 }'
  fi
}
end_the_build_of() {
  local me kids kid
  me="$(cat "/proc/$$/winpid" 2>/dev/null || echo "$$")"
  kids="$(process_table | awk -v caller="$1" -v me="$me" '
    { parent[$1] = $2; born[$1] = $3 }
    END {
      for (p = me; (p in parent) && p != caller && !(p in mine); p = parent[p])
        mine[p] = 1
      for (p in parent)
        if (parent[p] == caller && !(p in mine) && born[p] >= born[caller])
          print p
    }')"
  for kid in $kids; do
    if [ -e "/proc/$$/winpid" ]; then
      taskkill //F //T //PID "$kid" >/dev/null 2>&1
    else
      end_tree "$kid"
    fi
  done
  # shellcheck disable=SC2086
  echo "cargo_turn: what process $1 started ended —" \
    "$(echo ${kids:-nothing found})" >&2
}

# A script's `&` would leave cargo deaf to an interrupt, so one ends what it
# started. A hold reads what its caller writes it the same way.
# A signal leaves its word, and the round that finds it ends the run: ended
# in the trap, inside the wait, the shell itself aborted and cargo ran on
# (tool/nap.sh).
stopped=
trap 'stopped=130' INT
trap 'stopped=143' TERM
# 🆕A RUN THAT GIVES WAY (관제 2027-01-02): what nobody waits for in a turn —
# the engine's tests ahead of a landing (tool/lane.sh) — says so by
# CARGO_GIVES_WAY_MB, and ends, answering 75, where the machine is wanted:
# at once as its window opens, which a game of the user's opens too, and
# after three looks running at less real memory than that.
LOOK_EVERY="${CARGO_GIVES_WAY_LOOK:-20}"
low=0
wanted_elsewhere() {
  local free
  window_is_open && { echo "$(window_words)"; return 0; }
  free="$(cd "$TOOL_DIR/.." && bash tool/run.sh test_queue --free-memory 2>/dev/null | tr -d '\r')"
  if [ -n "$free" ] && [ "$free" -lt "$CARGO_GIVES_WAY_MB" ]; then low=$((low + 1)); else low=0; fi
  [ "$low" -ge 3 ] && echo "$free MB of memory left"
}

# Waits for what was just started, to its end or the ceiling, and answers
# as it did.
see_it_out() {
  local run=$1 started=$SECONDS looked=$SECONDS
  while kill -0 "$run" 2>/dev/null; do
    if [ -n "$stopped" ]; then
      end_tree "$run"
      exit "$stopped"
    fi
    if [ -n "${CARGO_GIVES_WAY_MB:-}" ] && [ $((SECONDS - looked)) -ge "$LOOK_EVERY" ]; then
      looked=$SECONDS
      # Not in a subshell: the looks are counted.
      if wanted_elsewhere >"$TURN/wanted"; then
        end_tree "$run"
        wait "$run" 2>/dev/null
        echo "cargo_turn: gave way after $((SECONDS - started)) s — $(cat "$TURN/wanted")" >&2
        exit 75
      fi
    fi
    if [ $((SECONDS - started)) -ge "$LIMIT" ]; then
      [ -z "$HOLD" ] || end_the_build_of "$CALLER"
      end_tree "$run"
      wait "$run" 2>/dev/null
      echo "cargo_turn: cargo ran past ${LIMIT} s — ended, with what it started" >&2
      exit 124
    fi
    nap 1
  done
  [ -z "$stopped" ] || exit "$stopped"
  wait "$run"
}
# Whether [$@] is a `test` with a build of its own to do first. Cargo
# refuses `--no-run` with `--doc`, whose tests are built as they run.
builds_first() {
  [ "$1" = test ] || return 1
  case " $* " in *" --no-run "* | *" --doc "*) return 1 ;; esac
}
if [ -n "$HOLD" ]; then
  say_folder
  cat <&0 >/dev/null &
  see_it_out $!
  exit
fi
# 🗣️AT IDLE, AS THE GATES RUN (유저 2026-12-18, card an-engine-test-
# waits-30-s-for-the-adapters-under-load-Q1 — tool/at_idle.sh says why):
# a cargo a session runs here by hand ran at Normal, and the land's Idle
# engine tests beside it starved. ⛔Not a hold: the hook's cargo is its
# caller's, under a `flutter` command this script did not start.
at_idle
[ -n "$OWN" ] || export CARGO_INCREMENTAL=0
export CARGO_TARGET_DIR="$SHARED_TARGET"
if builds_first "$@"; then
  began=$SECONDS
  cargo test --no-run "${@:2}" <&0 &
  see_it_out $! || exit
  # What a landing's line of times is made of (tool/lane.sh, step_took).
  echo "cargo_turn: built in $((SECONDS - began)) s" >&2
fi
cargo "$@" <&0 &
see_it_out $!
