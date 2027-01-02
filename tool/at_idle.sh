# THE MACHINE'S OWN WORK RUNS AT IDLE — sourced by tool/lane.sh (its gates)
# and tool/cargo_turn.sh (every cargo that takes the shared target's turn).
#
# `at_idle` lowers this shell, and Windows hands an Idle parent's class to
# everything it launches (measured 2026-10-08 — through a subshell, and
# through a bash script that execs a Windows program). With no PowerShell
# to ask (off Windows) it lowers nothing.
#
# 🗣️유저 2026-12-18, card an-engine-test-waits-30-s-for-the-adapters-under-
# load-Q1 「세션이 직접 부르는 cargo(cargo_turn.sh)도 Idle 로 낮춘다」: two
# watches of an engine test's adapter opening (12-17, 157 rounds · 12-18, 18)
# found an Idle probe 18–41 s where a Normal one beside it took 0.8–3.8 s,
# each time beside a session's cargo test running at Normal — the land's
# gate runs at Idle, a cargo a session calls by hand did not. At one class
# they share the machine instead of one starving the other.
#
# 🚨THE SHELL THAT CALLS IT, NOT THE SCRIPT'S (2026-12-27, card an-engine-
# test-waits-30-s-for-the-adapters-under-load): `$$` is the script's own
# process in every subshell of it, and a bundle's gates run in one (lane.sh,
# `stack_is_green`). So from 2026-11-17 on, the day bundles came, each land
# lowered the shell that waits, and its analyze and its tests ran at Normal
# beside the user's own programs — seen at 03:22 that night, fifty testers.
# ⛔$BASHPID is read here, on a line of its own: inside a `$( )` it is that
# substitution's.
#
# ⚠️TWO PLACES, NOT THREE: the Dart tools ask Windows the same for themselves
# (runAtIdle, tool/process_tree.dart) — change both or neither.
#
# 🗣️A LAND STANDS ONE CLASS UP (유저 2027-01-01, card bundles-leave-by-the-
# clock-Q1 「착지만 한 단계 올리고」): what a land runs while it holds the
# turn — LANE_LAND_TURN, tool/lane.sh — runs at BelowNormal. Measured that
# day on a machine eighty runs deep: at Idle beside the lanes' tests the
# engine's gate had 0.2 of a core for 1.6 threads that wanted one and stood
# 54 minutes; one class up, 5.1 of 6.4. ⛔Never Normal, which is the user's
# own programs', and ⛔nothing else here: the lanes' tests and cargo, and the
# release tests after a landing, stay at Idle.
# 🆕And what a land had run in its turn till 2027-01-02, and its worker runs
# before it now (LANE_ENGINE_AHEAD, lane.sh's cmd_engine_ahead): the engine's
# tests, from the moment they are built (cargo_turn.sh) — 관제 that day: at
# Idle beside the lanes' tests they had 0.7 of a core, and were ended at
# their 45 minutes with 1,602 of 2,183 green.
at_idle() {
  local class=Idle
  [ -z "${LANE_LAND_TURN:-}${1:+${LANE_ENGINE_AHEAD:-}}" ] || class=BelowNormal
  command -v powershell.exe >/dev/null 2>&1 || return 0
  local shell=$BASHPID me=
  { read -r me <"/proc/$shell/winpid"; } 2>/dev/null
  [ -n "$me" ] || return 0
  powershell.exe -NoProfile -NonInteractive -Command \
    "(Get-Process -Id $me).PriorityClass = '$class'" >/dev/null 2>&1 || true
}
