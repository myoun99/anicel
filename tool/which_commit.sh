#!/usr/bin/env bash
# WHICH COMMIT OF A BUNDLE MADE A TEST RED — the red tests alone, asked of
# half after half.
#
#   bash tool/which_commit.sh <worktree> <base> <tip> <test file…>
#   bash tool/which_commit.sh <worktree> <base> <tip> --crate <package> [<test name>]
#
# <tip> is the bundle's end, where the tests are red; <base> is what it is
# laid on. <worktree> is one nobody else uses, clean: it is moved from commit
# to commit, and put back at the end. It says the first red commit, and the
# branches of this machine that hold one of that name — the lane that goes
# down, by itself, while the rest lands (관제 2027-01-01, card bundles-leave-
# by-the-clock: 「빨강은 그 레인만 내린다」).
#
# ↩️A bundle was asked again whole, or its lanes read by eye. `lane.sh land
# a b c` halves too, but it asks every gate of each half, and a bundle laid
# by hand is one branch it cannot take apart. Here each step is the red
# files: eight steps for a bundle of 166 commits, two for one of four.
#
# 🚨A RED THAT COMES AND GOES ENDS IT: the tip is asked first, and at the end
# the commit before the one found and the one found itself, once more. Green
# at the tip, red before it or green at it the second time, and no commit is
# named — a name would send a lane away for a flake.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ $# -ge 4 ] || { sed -n '5,6p' "$0" >&2; exit 2; }
AT="$1" BASE="$2" TIP="$3"; shift 3
fail() { echo "which_commit: $*" >&2; exit 2; }
[ -e "$AT/.git" ] || fail "$AT is no worktree"
[ "$(git -C "$AT" rev-parse --path-format=absolute --git-common-dir)" \
  != "$(git -C "$AT" rev-parse --path-format=absolute --git-dir)" ] \
  || fail "$AT is the main checkout — give it a worktree nobody uses"
[ -z "$(git -C "$AT" status --porcelain)" ] || fail "$AT holds what nobody committed"
BASE="$(git -C "$AT" rev-parse -q --verify "$BASE^{commit}")" || fail "the base is no commit"
TIP="$(git -C "$AT" rev-parse -q --verify "$TIP^{commit}")" || fail "the tip is no commit"
git -C "$AT" merge-base --is-ancestor "$BASE" "$TIP" || fail "the tip is not laid on the base"
WAS="$(git -C "$AT" symbolic-ref -q --short HEAD || git -C "$AT" rev-parse HEAD)"
trap 'git -C "$AT" checkout -q --force "$WAS"' EXIT
LIST="$(mktemp "${TMPDIR:-/tmp}/which-commit.XXXXXX")"
LOG="$AT/build/which-commit.log"; mkdir -p "$AT/build"; : >"$LOG"

# Whether the tests are red at the commit $1. A file that is not there yet
# is no red of that commit's.
red_at() {
  local rc=0 file
  git -C "$AT" checkout -q --detach "$1" || fail "could not stand on $1"
  echo "== $1" >>"$LOG"
  if [ "$CRATE" ]; then
    (cd "$AT/packages/gpu_engine/rust" && bash "$HERE/cargo_turn.sh" \
      test --locked --offline -p "${TESTS[@]}") >>"$LOG" 2>&1 || rc=$?
  else
    : >"$LIST"
    for file in "${TESTS[@]}"; do [ ! -e "$AT/$file" ] || echo "$file" >>"$LIST"; done
    [ -s "$LIST" ] || { echo "  ${1:0:10} the tests are not there yet"; return 1; }
    (cd "$AT" && bash "$HERE/run.sh" affected_tests --files-from "$LIST" \
      --no-bundle) >>"$LOG" 2>&1 || rc=$?
    # A run that reached no verdict says nothing of the commit.
    grep -qa '^\[affected\] \(PASSED\|FAILED\)' <(sed -n "/^== $1/,\$p" "$LOG") \
      || fail "the run at ${1:0:10} came to no verdict: $LOG"
  fi
  if [ "$rc" -eq 0 ]; then echo "  ${1:0:10} green"; return 1; fi
  echo "  ${1:0:10} red"
}

CRATE=
[ "$1" = --crate ] && { CRATE=1; shift; [ $# -ge 1 ] || fail "--crate names a package"; }
TESTS=("$@")
COMMITS=()
while IFS= read -r commit; do COMMITS+=("$commit"); done \
  < <(git -C "$AT" rev-list --reverse "$BASE..$TIP")
[ "${#COMMITS[@]}" -gt 0 ] || fail "nothing lies between the base and the tip"
echo "which_commit: ${#COMMITS[@]} commit(s), ${#TESTS[@]} word(s) of tests"
red_at "$TIP" || { echo "which_commit: green at the tip — a red that comes and goes, and no commit's"; exit 1; }
low=-1 high=$(( ${#COMMITS[@]} - 1 )) # low is green, high red
while [ $(( high - low )) -gt 1 ]; do
  mid=$(( (low + high) / 2 ))
  if red_at "${COMMITS[$mid]}"; then high=$mid; else low=$mid; fi
done
before="$BASE"; [ "$high" -eq 0 ] || before="${COMMITS[$((high - 1))]}"
if red_at "$before"; then
  echo "which_commit: red at ${before:0:10} too — it was so before, or it comes and goes; no commit named"
  exit 1
fi
found="${COMMITS[$high]}"
if ! red_at "$found"; then
  echo "which_commit: green at ${found:0:10} the second time — it comes and goes; no commit named"
  exit 1
fi
subject="$(git -C "$AT" log -1 --format=%s "$found")"
echo "which_commit: $(git -C "$AT" log -1 --format='%h %s' "$found")"
git -C "$AT" log --branches='work/*' --fixed-strings --grep="$subject" \
  --source --format='%S	%s' "^$BASE" \
  | while IFS='	' read -r branch said; do
      [ "$said" = "$subject" ] && echo "  on ${branch#refs/heads/}"
    done | sort -u
exit 0
