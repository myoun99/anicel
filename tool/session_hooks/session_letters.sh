#!/usr/bin/env bash
# What other sessions left for this one, put in front of it — at the start of
# a turn and at its end.
#
#   bash session_letters.sh <board folder> <board address> <start|stop>
#
# 유저 2026-10-07 (the-board-is-one-server-for-both-machines-Q2: 「글은
# 카드의 흐름에 적고, 「전달」 보기는 그것을 모아 보여 주기만 한다」 — 그
# 안의 문장: 「세션은 턴이 시작하고 끝날 때 자기 앞의 안 읽은 줄을 훅이 보여
# 준다」). Two machines run sessions under two accounts, and a session's own
# messages do not cross accounts; the board is the one thing both reach. A
# session leaves a line for another by naming its 담당 (`"to"`), and this is
# the half that delivers it.
#
# ⚠️IT CANNOT WAKE A SESSION THAT IS DOING NOTHING. A hook runs when a turn
# starts or ends; a letter left for an idle session waits for its next turn.
#
# WHO THIS SESSION IS: the 담당 it registered with `tool/board_me.dart`,
# kept in the board folder under `.session-names/<session id>` — a fact of
# this machine, never on the board. A session that registered nothing is
# told once how to, at the start of a turn, and is otherwise left alone.
#
# IT ASKS THE SERVER, never the records: taking a letter marks it read, and
# the server is the one hand that writes the board. The letters come back as
# text and are marked by that same request (`takeLetters` says why it is one
# act).
#
# THIS RUNS ON EVERY PROMPT, so a session with no name costs no process: the
# id is cut out of the payload and the name file is read by the shell itself.
# Fails OPEN everywhere — no folder, no name, no server, no curl: a turn is
# never held by a letter that could not be fetched.
set -u

MEM="${1:-}"
[ -d "$MEM" ] || exit 0
BOARD="${2:-}"
WHEN="${3:-start}"
[ -n "$BOARD" ] || exit 0

here=${BASH_SOURCE[0]%/*}
[ "$here" != "${BASH_SOURCE[0]}" ] || here=.
. "$here/hook_reads.sh"
read_payload
. "$here/hook_asks.sh"
read_session "$MEM" || exit 0

# 🚨HOOKS THAT ARE NOT THE REPOSITORY'S SAY SO (관제 2027-01-01, 유저
# 「시간지나서 안하게 되지 않도록 하자」): what runs in front of a command is
# what this machine's settings name, and those are written by install.dart,
# by hand, after it changed — a step to remember. It leaves what it was
# installed from (the record's first line is the command that did it); a
# turn begins by holding that against the file, with no program, and says it
# once a session. Here, as every machine's settings have called this script
# since the first of them.
stale=
TOLD="$MEM/.session-names/.hooks-told.$sid"
if [ "$WHEN" = start ] && [ ! -e "$TOLD" ]; then
  . "$here/../exe_stamp.sh"
  whole "$MEM/.hooks-installed" || true
  installed=$WHOLE
  whole "$here/install.dart" || true
  if [ -n "$WHOLE" ] && [ "${installed#*$'\n'}" != "$WHOLE" ]; then
    how="${installed%%$'\n'*}"
    stale="🪝 이 기계의 훅이 낡았습니다 — 등록된 것이 리포의 install.dart 와 다릅니다(지킴이가 덜 돕니다). 설치는 유저나 관제의 손으로 한 번: ${how:-본진에서 tool/session_hooks/install.dart(쓰는 법은 그 파일 머리)}"
    mkdir -p "$MEM/.session-names" 2>/dev/null && : > "$TOLD"
  fi
fi

if [ -z "$name" ]; then
  # Said once a session, and only where a turn begins: an end is no place
  # to learn a new thing.
  [ "$WHEN" = start ] || exit 0
  [ -e "$MEM/.session-names/.asked.$sid" ] && exit 0
  mkdir -p "$MEM/.session-names" 2>/dev/null && : > "$MEM/.session-names/.asked.$sid"
  . "$here/hook_says.sh"
  say_context UserPromptSubmit "${stale:+$stale

}📨 이 세션은 보드에 담당 이름을 등록하지 않았습니다 — 다른 세션이 이 세션 앞으로 남긴 전달을 받으려면 한 번 등록하세요:
  bash tool/run.sh board_me <담당 이름>   (예: 보드/인프라 · 공통 · 타임라인/콘티 · 캔버스 베이스 패널)
등록하면 남기는 법도 그 명령이 알려 줍니다. 담당이 없는 세션이면 그대로 두면 됩니다. 이 안내는 다시 나오지 않습니다."
  exit 0
fi

# WHO ASKS (card two-sessions-answer-to-one-owner-name, 12-01): this
# session, its machine, and when it registered its 담당 — the name file's
# time, which board_me writes — so the server hands a name's letters to the
# one session that holds it (tool/board_letter_holders.dart) and says so to
# another that asks under the same name. A `stat` that cannot say leaves
# the time out, and the server then takes the letters as it did before.
registered=$(stat -c %Y "$MEM/.session-names/$sid" 2>/dev/null) || registered=""
machine="${COMPUTERNAME:-${HOSTNAME:-}}"
set -- "to=$name" "session=$sid" "machine=$machine"
[ -z "$registered" ] || set -- "$@" "registered=$registered"
text=$(ask_board "$MEM" POST "${BOARD%/}/letters/take" "$@" "when=$WHEN") \
  || text=
[ -z "$stale" ] || text="$stale${text:+

$text}"
[ -n "$text" ] || exit 0

. "$here/hook_says.sh"
if [ "$WHEN" = stop ]; then
  say_block "$text

(턴을 끝내기 전에 온 전달입니다 — 읽고, 할 일이 있으면 하고, 없으면 그대로 끝내면 됩니다.)"
else
  say_context UserPromptSubmit "$text"
fi
