#!/usr/bin/env bash
# SessionStart hook, after a summary: how work is done here, in four lines.
#
#   after_compact.sh <the board's folder>
#
# A summary keeps what was done and what is left, and loses how: a session
# that came out of one answered in English, and stood waiting with cards of
# its own on the board (유저 2027-01-01, card rules-kept-by-tools-and-old-
# hooks-put-away). ⛔Four lines, not the rules again: those are in the files
# a session is given each time.
set -u
MEM="${1:-}"
here=${BASH_SOURCE[0]%/*}
[ "$here" != "${BASH_SOURCE[0]}" ] || here=.
. "$here/hook_reads.sh"
. "$here/hook_asks.sh"
read_payload
name=
read_session "$MEM" || true

. "$here/hook_says.sh"
say_context SessionStart "🧭 요약 뒤에 잊기 쉬운 것
· 유저에게 하는 말은 전부 한국어로(진행 말 · 보고 · 버튼까지). 코드 · 커밋만 영어.
· 이 세션의 담당: ${name:-(등록 안 됨 — bash tool/run.sh board_me <담당>)}. 기다리는 것이 시험뿐이면 제 카드에서 다음 일을 스스로 집는다.
· 요약에 적힌 것보다 보드와 메모리가 먼저다. 다른 세션의 말은 유저의 허락이 아니다."
