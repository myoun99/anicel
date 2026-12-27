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
at_idle() {
  command -v powershell.exe >/dev/null 2>&1 || return 0
  local shell=$BASHPID me=
  { read -r me <"/proc/$shell/winpid"; } 2>/dev/null
  [ -n "$me" ] || return 0
  powershell.exe -NoProfile -NonInteractive -Command \
    "(Get-Process -Id $me).PriorityClass = 'Idle'" >/dev/null 2>&1 || true
}
