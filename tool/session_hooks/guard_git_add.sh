#!/usr/bin/env bash
# PreToolUse guard: a blanket `git add` never runs in this repo.
#
# 2026-08-23, two zero-byte files with typo names -- `downs=2` and `seen=6783`,
# the debris of a mistyped shell redirect -- were committed to a PUBLIC
# repository in c72e6d01 (#1186). Nothing referenced them; the damage was that
# they were there, in public, looking like they might mean something.
#
# A blanket add is the only way that happens. The rule against it has been
# written down for months and had nothing behind it.
#
# THIS COSTS NOTHING WHEN IT DOES NOT FIRE: the settings entry filters on
# `Bash(git *)`, so a non-git command never even spawns this.
#
# MATCHING PROSE IS NOT A SAFE DIRECTION TO BE WRONG IN. Three versions, each
# broken in a way only a test could show:
#   v1 matched the words anywhere in the payload. Within the hour it refused a
#      heredoc that merely WROTE ABOUT the rule, then refused the command that
#      would have fixed this file. A guard that blocks writing about itself is
#      a guard that gets uninstalled.
#   v2 anchored to `^git` and silently stopped blocking ANYTHING: the hook is
#      handed the whole JSON payload, so the command sits inside a quoted
#      string and never starts a line. Worse than blunt -- it still looks
#      installed.
#   v3 (v2 + splitting on `"` to reach inside the JSON) turned every quoted
#      string in the command into a command position, so a shell one-liner
#      that merely QUOTED the words was refused again.
# The fix is to stop guessing at the text and take the field, and to read it
# as the shell does (hook_reads.sh's shell_walk, as guard_bare_cd.sh).
# ↩️v4 cut the field out with sed, to the payload's last quote, and split it
# at `;`, `|` and `&`: a call carries a `description` after its command, so
# a `git add .` that ended the command had a quote after its dot, and passed
# (2026-12-24, found as this guard was read against the others).
set -u

here=${BASH_SOURCE[0]%/*}
[ "$here" != "${BASH_SOURCE[0]}" ] || here=.
. "$here/hook_reads.sh"
read_payload
# No refusal without the word and what makes it blanket, side by side.
[[ $payload =~ add([[:space:]]|\\[nt])+(-A|--all|\.) ]] || exit 0

blanket=$(awk "$READS_AWK"'
# git, past its own options, told to `add` everything.
function on_command(scope, n, words,    k) {
  for (k = 1; k <= n; k++)
    if (words[k] !~ /^[A-Za-z_][A-Za-z_0-9]*=/ && !prefix_word(words[k])) break
  if (k > n || words[k] != "git") return
  for (k++; k <= n && words[k] ~ /^-/; k++)
    if (words[k] == "-C" || words[k] == "-c") k++
  if (k >= n || words[k] != "add") return
  if (words[k + 1] ~ /^(-A|--all|\.)$/) refused = "refuse"
}
BEGIN { RS = "\001" }
{
  text = payload_command()
  if (NO_COMMAND) exit
  shell_walk(text, "0", 0)
  printf "%s", refused
}' <<<"$payload")

[ -z "$blanket" ] && exit 0

. "$here/hook_says.sh"
say_deny '⛔ 전체 스테이징(-A / --all / .)은 이 리포에서 금지입니다. 2026-08-23 에 이걸로 오타 파일 둘(`downs=2`·`seen=6783`)이 공개 리포에 커밋됐습니다(c72e6d01). 올릴 파일 경로를 직접 적으세요.'
