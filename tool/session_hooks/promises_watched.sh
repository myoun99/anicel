#!/usr/bin/env bash
# Stop hook: the control tower's watch on what was agreed is running.
#
#   promises_watched.sh <the board's folder> <the memory folder>
#
# The tower's promises.mjs wakes it when a number the user agreed on has
# quietly stopped being kept — the line stood at ten seats for weeks where
# eighteen had been measured (유저 2027-01-01: 「이번에도 기껏 개선한게
# 시간지나서 안하게 되지 않도록 하자」). It runs as the tower's own background
# task, so a restart or a summary ends it and nobody is told. A hook always
# runs: this one reads, off what Claude Code hands it, whether it is there.
#
# ⛔ONCE a turn, and to the tower alone. Starts no program.
set -u
MEM="${1:-}"
WATCH="${2:-}/control-tower/promises.mjs"
[ -n "$MEM" ] && [ -f "$WATCH" ] || exit 0
here=${BASH_SOURCE[0]%/*}
[ "$here" != "${BASH_SOURCE[0]}" ] || here=.
. "$here/hook_reads.sh"
. "$here/hook_asks.sh"
read_payload
read_session "$MEM" || exit 0
[ "$name" = 관제 ] || exit 0
[[ "$payload" =~ \"stop_hook_active\"[[:space:]]*:[[:space:]]*true ]] && exit 0
# ⚠️The LAST of the name, its quotes bare (next_card.sh says why), and
# nothing of what was said.
case "$payload" in *'"background_tasks"'*) ;; *) exit 0 ;; esac
tasks="${payload##*\"background_tasks\"}"
tasks="${tasks%%\"session_crons\"*}"
tasks="${tasks%%\"last_assistant_message\"*}"
case "$tasks" in *promises.mjs*) exit 0 ;; esac

. "$here/hook_says.sh"
say_block "🔕 약속의 감시(promises.mjs)가 꺼져 있습니다 — 유저와 정한 수가 조용히 바뀌어도 아무도 모릅니다. 배경으로 켜세요: node $WATCH"
