#!/usr/bin/env bash
# WHAT A HOOK ASKS THE BOARD'S SERVER, and for whom: which session this is,
# the 담당 it registered, and one request. Sourced, never run — after
# hook_reads.sh, whose read_payload fills $payload.
#
# session_letters.sh held all of it until 2027-01-01, when next_card.sh came
# to ask the same server for the same session.

# read_session <board folder>: $payload's session → $sid, and the 담당 it
# registered with `tool/board_me.dart` → $name, empty where it registered
# none. False where the payload names no session. The shell reads both
# itself: no program is started (hook_reads.sh says what one costs).
read_session() {
  sid='' name=''
  case "$payload" in
    *'"session_id"'*) ;;
    *) return 1 ;;
  esac
  sid="${payload#*\"session_id\"}"
  sid="${sid#*\"}"
  sid="${sid%%\"*}"
  [ -n "$sid" ] || return 1
  if [ -f "$1/.session-names/$sid" ]; then
    IFS= read -r name < "$1/.session-names/$sid" || true
    name="${name%$'\r'}"
  fi
}

# ask_board <board folder> <GET|POST> <address> <field=value>…: the server's
# answer on stdout; false where it cannot be had.
#
# Everything curl is told goes in on its standard input and nothing on its
# command line. The door's secret, because a command line is something other
# processes can read.
# 🚨AND THE NAME, not for secrecy: a Windows program is handed its command
# line in the machine's own code page, and a Korean 담당 on curl's command
# line arrived as something else — the server was asked for the letters of a
# name nobody has, and answered, correctly, that there were none.
# 🧪2026-10-07, against a real server: a letter left for 「타임라인/콘티」 was
# never delivered, while a notice to everyone was (that one matches any
# reader), so it looked half alive. What curl reads from a file it takes
# byte for byte.
#
# One program, not a pipe of two shells beside it.
ask_board() {
  local folder=$1 method=$2 address=$3 secret='' asks='' field
  shift 3
  command -v curl >/dev/null 2>&1 || return 1
  if [ -s "$folder/.board-token" ]; then
    IFS= read -r secret < "$folder/.board-token" || true
    secret="${secret%$'\r'}"
  fi
  [ -z "$secret" ] || asks="header = \"Authorization: Bearer $secret\"
"
  asks+="request = \"$method\"
get
"
  for field in "$@"; do
    field="${field//\\/\\\\}"
    asks+="data-urlencode = \"${field//\"/\\\"}\"
"
  done
  asks+="url = \"$address\"
"
  curl -s -f -m 5 -K - 2>/dev/null <<<"$asks"
}
