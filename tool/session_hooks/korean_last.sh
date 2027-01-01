#!/usr/bin/env bash
# Stop hook: what a session says last is in Korean.
#
# The user reads Korean, and the rule stands in two files every session is
# given. It is still the first thing a long stretch in English code, or a
# summary of it, makes a session forget (유저 2027-01-01, card rules-kept-
# by-tools-and-old-hooks-put-away: what was only said is to be held by a
# tool).
#
# WHAT IS HELD, and once: a last message of four words or more with no
# Korean letter in it at all. A Korean sentence with a command, a sha or a
# file's name in it has one.
#
# ⛔ONCE: while a hook keeps a turn going `stop_hook_active` is true, and
# the turn ends as it likes. Starts no program.
set -u
here=${BASH_SOURCE[0]%/*}
[ "$here" != "${BASH_SOURCE[0]}" ] || here=.
. "$here/hook_reads.sh"
# Read as bytes, whatever the machine's own letters are.
LC_ALL=C
read_payload
[[ "$payload" =~ \"stop_hook_active\"[[:space:]]*:[[:space:]]*true ]] && exit 0
[[ "$payload" =~ \"last_assistant_message\"[[:space:]]*:[[:space:]]*\"(([^\"\\]|\\.)*)\" ]] || exit 0
said=${BASH_REMATCH[1]}
# A Korean letter is three bytes, the first of them EA to ED; or JSON's own
# spelling of one, AC00 to D7A3.
[[ "$said" =~ [$'\xea'-$'\xed'] ]] && exit 0
[[ "$said" =~ \\u([aA][c-fC-F]|[bBcC][0-9a-fA-F]|[dD][0-7])[0-9a-fA-F][0-9a-fA-F] ]] && exit 0
[[ "$said" =~ [A-Za-z]+[^A-Za-z]+[A-Za-z]+[^A-Za-z]+[A-Za-z]+[^A-Za-z]+[A-Za-z]+ ]] || exit 0

. "$here/hook_says.sh"
say_block "🗣️ 마지막 말에 한국어가 한 글자도 없습니다. 유저는 한국어로 읽습니다 — 같은 내용을 한국어로 다시 말하세요(코드 · 커밋 · 파일 이름은 그대로)."
