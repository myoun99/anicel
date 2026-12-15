#!/usr/bin/env bash
# PreToolUse guard: a cargo that would build into the trunk's shared target
# folder runs in its turn (tool/cargo_turn.sh), or not at all.
#
# 관제 2026-11-06 (native-memory-safety): two cargos in that folder at once
# replace each other's builds — a land's doc-tests failed twice with
# `E0463 can't find crate for media` while another checkout built under
# them. "No cargo there while a gate runs" was written down and broken the
# same day; tool/cargo_turn.sh is the turn, and this keeps a session from
# walking past it.
#
# WHAT IS REFUSED: `cargo` where a command starts — after `;` `&&` `||`
# `|`, a newline or a bracket, past the words in front of it that only run
# what follows (`NAME=value` · timeout · env · nice · time · command · exec
# — hook_reads.sh, `command_starts`) — running a subcommand that builds (build · check · test · run · bench ·
# clippy · doc · rustc · rustdoc · fix, and their one-letter forms), in a
# call that names the engine's crate folders or their `target` in any
# checkout — the trunk's or a lane's, written out, relative, or under a
# variable — or that builds where it cannot be read: a `cd` · `pushd` to a
# variable, or a `--manifest-path` in one.
# WHAT RUNS: the turn itself (`bash tool/cargo_turn.sh …`, where `cargo`
# is an argument); a cargo whose CARGO_TARGET_DIR is somewhere else; a
# cargo in the fuzz crate (a workspace of its own) or in a crate outside
# the engine written out; a cargo that builds nothing (metadata · tree ·
# fmt …); `cargo` that is only a word in a sentence.
# 🆕A LANE TOO, AND A PLACE NOT READ (관제 2026-12-14 00:21, card the-
# shared-target-guard-misses-a-cargo-run-through-a-variable-path): a lane's
# `cd $R && cargo …` built a target of its own, 3.4 GB on C:. Until then a
# lane's folder was let through as 「its own target」 — true of the builds
# it replaces (none), not of the disk: cargo_turn.sh's WHY is that one
# target per checkout does not fit on C:, so every checkout builds in the
# trunk's. And the guard read only the trunk's path written out, so a
# variable walked past it. ⚠️A variable may hold anything; what it holds is
# not read, so it is taken for the engine — the refusal says how to run a
# cargo elsewhere.
#
# ⚠️This reads words, not the whole shell (guard_bare_cd.sh does that for
# `cd`): a heredoc whose body has a line starting with a building cargo, in
# a call that also names the trunk's crate, is refused too. The refusal says
# how to run it, so the cost of that mistake is one more call.
# ⛔NOT TO THE LAST QUOTE (guard_bare_cd.sh's lesson): the command is read
# up to the first quote the JSON does not escape, so the call's
# `description` after it is never read as a command.
set -u

payload=$(cat)
case "$payload" in *cargo*) ;; *) exit 0 ;; esac

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

. "$here/hook_reads.sh"
text=$(printf '%s' "$payload" | command_text)
names=$(printf '%s' "$text" | awk '
BEGIN { RS = "^$" }
{
  low = tolower($0)
  gsub(/\/\/+/, "/", low)
  # The fuzz crate is a workspace of its own, with its own target.
  gsub(/gpu_engine\/rust\/fuzz/, "", low)
  # The engine in any checkout, however it is written before it.
  engine = index(low, "gpu_engine/rust")
  shared = index(low, "gpu_engine/rust/target")
  # Where a cargo builds, under a variable.
  q = "[\"'"'"']?"
  unread = low ~ ("(^|[;&|(){}`\n][ \t]*)(cd|pushd)[ \t]+" q "[$`]") ||
    low ~ ("--manifest-path[ \t=]+" q "[$`]")
  elsewhere = (low ~ /cargo_target_dir=/) && !shared
  if (shared || ((engine || unread) && !elsewhere)) print "names"
}')
[ "$names" = names ] || exit 0

verdict=$(printf '%s' "$text" | command_starts | awk '
{
  w = split($0, words, /[ \t]+/)
  first = words[1]
  sub(/^.*\//, "", first)
  if (first != "cargo" && first != "cargo.exe") next
  for (k = 2; k <= w; k++) {
    word = words[k]
    if (word ~ /^\+/) continue
    if (word ~ /^-/) {
      if (word ~ /^(--manifest-path|--config|-Z|-C|--color)$/) k++
      continue
    }
    if (word ~ /^(build|b|check|c|test|t|run|r|bench|clippy|doc|d|rustc|rustdoc|fix)$/) {
      print "refuse"
      exit
    }
    break
  }
}')

[ "$verdict" = refuse ] || exit 0

. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/hook_says.sh"
say_deny '⛔ 트렁크의 공유 target(packages/gpu_engine/rust/target)에 짓는 cargo 는 차례를 잡고 돈다: `bash tool/cargo_turn.sh <cargo 인자>` — 트렁크든 레인이든 그 자리에서. 두 cargo 가 겹치면 서로의 빌드를 갈아 끼운다(11-06 착지 게이트의 doc-test 가 `E0463 can'"'"'t find crate for media` 로 두 번 떨어졌다). 레인도 같다 — 레인 폴더의 제 target 은 C: 에 3.4 GB 를 쌓았다(12-14). 변수로 적은 자리(cd $R · --manifest-path $M)는 읽지 못해 엔진으로 본다 — 엔진 밖이면 경로를 글자로 쓴다. 공유가 필요 없으면 CARGO_TARGET_DIR 를 다른 곳(예: D:\rust\target-<이름>)에 두면 그대로 돈다.'
