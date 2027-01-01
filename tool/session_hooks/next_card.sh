#!/usr/bin/env bash
# Stop hook: a session that would end its turn with nothing but tests to wait
# for is shown ONE card of its own first.
#
#   bash next_card.sh <board folder> <board address>
#
# 🗣️유저 2027-01-01, sessions-pull-their-own-next-work-Q2 「훅 넣자」. That
# sessions take their next work themselves was law since that night, in words
# alone, and the same day three of them stood 23 to 47 minutes waiting on
# tests. What is shown, and which card, is the server's (board_next_card.dart).
#
# IT SHOWS, AND DOES NOT HOLD: the turn goes on once, and a session with
# nothing to do says why and rests. ⛔Never a loop, by four things:
#  · a turn already going on for a hook (`stop_hook_active`) is left alone;
#  · a card is shown to a session once;
#  · a session is shown one in an hour at most;
#  · Claude Code ends a turn its hooks carried on eight times in a row.
# `.no-next-card` in the board folder turns it off on this machine.
#
# WAITING ON TESTS is read from `background_tasks`, the work in flight as
# Claude Code hands it to a Stop hook: one of its commands is a test's run,
# and no helper of the session's own (a subagent, a workflow) is at work —
# what that brings back is the session's next work. A session with nothing
# in flight has ended its turn because it is done, or waits for a person.
#
# THIS RUNS AT THE END OF EVERY TURN, and starts no program until it is to
# ask. Fails OPEN everywhere, as session_letters.sh does.
set -u

MEM="${1:-}"
[ -d "$MEM" ] || exit 0
BOARD="${2:-}"
[ -n "$BOARD" ] || exit 0
[ ! -e "$MEM/.no-next-card" ] || exit 0

here=${BASH_SOURCE[0]%/*}
[ "$here" != "${BASH_SOURCE[0]}" ] || here=.
. "$here/hook_reads.sh"
read_payload
[[ "$payload" =~ \"stop_hook_active\"[[:space:]]*:[[:space:]]*true ]] && exit 0
# ⚠️The LAST of the name, and its quotes bare: what the session said stands in
# the payload too, and there a quote is escaped.
case "$payload" in
  *'"background_tasks"'*) ;;
  *) exit 0 ;;
esac
tasks="${payload##*\"background_tasks\"}"
tasks="${tasks%%\"session_crons\"*}"
tasks="${tasks%%\"last_assistant_message\"*}"
[[ "$tasks" =~ (affected_tests|test_queue|named_mutants|master_check|cargo_turn|lane\.sh|flutter\ test) ]] || exit 0
[[ "$tasks" =~ \"type\"[[:space:]]*:[[:space:]]*\"(subagent|workflow|teammate) ]] && exit 0

. "$here/hook_asks.sh"
read_session "$MEM" || exit 0
[ -n "$name" ] || exit 0

# The time it was last shown one, and the cards shown, a line each.
SHOWN="$MEM/.session-names/.next-card.$sid"
printf -v now '%(%s)T' -1
last=0 ids=''
if [ -f "$SHOWN" ]; then
  { IFS= read -r last; while IFS= read -r id; do ids+="$id,"; done; } < "$SHOWN"
  [[ "$last" =~ ^[0-9]+$ ]] || last=0
fi
[ $((now - last)) -ge 3600 ] || exit 0

text=$(ask_board "$MEM" GET "${BOARD%/}/next-card" "to=$name" "shown=$ids") \
  || exit 0
card="${text%%$'\n'*}"
[ -n "$card" ] && [ "$card" != "$text" ] || exit 0
# Kept before it is said: one that cannot be kept would be shown every turn.
{ printf '%s\n' "$now"; printf '%s' "${ids//,/$'\n'}"; printf '%s\n' "$card"; } \
  2>/dev/null > "$SHOWN" || exit 0

. "$here/hook_says.sh"
say_block "${text#*$'\n'}"
