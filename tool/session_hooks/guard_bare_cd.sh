#!/usr/bin/env bash
# PreToolUse guard: a `cd` that would move the session never runs.
#
# A Bash call's working directory outlives the call, and the harness moves
# the SESSION there with it: one `cd <lane> && grep ...` and every later
# relative path reads the lane, a landing deletes the directory the shell
# sits in, and the next call starts nowhere (2026-10-08). Twenty-one times
# from 2026-10-14 to 10-16, on both machines and in three sessions, each
# time with the rule written down in front of it (board
# a-bare-cd-into-a-lane-is-refused): a lane, a folder of the main checkout,
# a path in a variable, a leftover `cd` in front of a subshell. Writing it
# down did not stop it, so this does.
#
# WHAT IS REFUSED: a `cd` where it runs in the session's own shell — at
# the top level of the command, a `{ }` group or a loop body included,
# whatever the path looks like (a variable, `2>/dev/null` after it).
# WHAT RUNS: a `cd` inside `( )`, `$( )` or backticks — a subshell,
# which takes its directory with it when it ends — and any `cd` that is only
# TEXT: quoted, in a comment, in a heredoc's body.
#
# ⚠️ONE `cd` IS LET THROUGH: back to the main checkout itself, the place a
# session stands — the way back if anything ever moved it.
#
# THIS READS THE SHELL, NOT THE WORDS (guard_git_add.sh's three versions
# say why): `.tool_input.command` is read out of the payload as the JSON
# string it is, and walked by the quoting, nesting and heredoc rules a shell
# reads it by. `jq` is not on PATH here, hence awk. ↩️The walk was written
# here; since 2026-12-16 it is hook_reads.sh's (shell_walk), which
# guard_shared_target.sh walks too.
#
# ⛔NOT TO THE LAST QUOTE, as guard_git_add.sh cut it: the payload goes on
# after the command (`description`, then the hook's own fields), and a `cd`
# that ends the command took that tail in as its path — `cd` alone read as
# `cd"},"description":...` and ran.
set -u

here=${BASH_SOURCE[0]%/*}
[ "$here" != "${BASH_SOURCE[0]}" ] || here=.
. "$here/hook_reads.sh"
root=${here%/tool/session_hooks}
if [[ $here != */tool/session_hooks || ! $root =~ ^(/|[A-Za-z]:/) || $root == */..* ]]
then root="$(cd "$here/../.." && pwd)"
elif [[ $root =~ ^([A-Za-z]):(/.*)$ ]]
then root="/${BASH_REMATCH[1],,}${BASH_REMATCH[2]}"; fi

read_payload
# No refusal without a `cd` — and the way back to the root, which stands in
# front of most commands, is none: taken out where the command ends there.
after_command
for ends in ';' ' ;' '&&' ' &&' '\n' '"'; do
  asked=${asked//cd "$root$ends"/"$ends"}
done
case "$asked" in *cd*) ;; *) exit 0 ;; esac

bare=$(awk -v root="$root" "$READS_AWK"'
# A cd in the session own shell — at the top: not in ( ), $( ) or
# backticks — is refused unless it goes to the root.
function on_command(scope, n, words,    k, target) {
  if (scope != "0") return
  for (k = 1; k <= n; k++)
    if (words[k] !~ /^[A-Za-z_][A-Za-z_0-9]*=/ && !prefix_word(words[k])) break
  if (k > n || words[k] != "cd") return
  target = ""
  for (k++; k <= n; k++)
    if (words[k] !~ /^-/ || words[k] == "-") { target = words[k]; break }
  if (target == "" || norm_path(target) != norm_path(root))
    refused = refused (refused == "" ? "" : " | ") "cd" \
      (target == "" ? "" : " " target)
}
BEGIN { RS = "\001" }
{
  text = payload_command()
  if (NO_COMMAND) exit
  shell_walk(text, "0", 0)
  printf "%s", refused
}' <<<"$payload")

[ -z "$bare" ] && exit 0

. "$here/hook_says.sh"
say_deny "⛔ 맨 \`$bare\` — 세션의 자리를 옮깁니다(10-14~16 스물한 번: 레인 · 본진 하위 폴더 · \`cd \$변수\` · 서브셸 앞의 찌꺼기). 괄호 서브셸 \`( cd X && … )\` · 절대 경로 · \`git -C <경로>\` 로 쓰세요. 통과하는 맨 \`cd\` 는 본진으로 돌아오는 \`cd $root\` 하나입니다."
