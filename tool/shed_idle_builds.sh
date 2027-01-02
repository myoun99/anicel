#!/usr/bin/env bash
# AN IDLE WORKTREE'S BUILD GOES — every worktree of this repository in
# which no file changed for three days, and every lane that has landed,
# loses what is in its build/, but the logs at build/'s top.
#
#   bash tool/shed_idle_builds.sh [--list]
#
# A line for each worktree whose build/ went, and the drive's free GB
# before and after. --list names them and takes nothing. Exit 1 when a
# build/ could not go whole (a file of it held open), 2 outside a checkout.
#
# 🗣️WHY (유저 2026-12-18, card the-main-pc-c-drive-keeps-filling-up-Q11
# 「사흘 넘게 안 바뀐 워크트리의 build/ 만 지운다」): in six days the
# worktrees went from 38 to 47 and from 20.4 to 39.9 GB, the most of what
# filled C: that week — the largest of it a probe's Android release build,
# 2.3 GB, which no one would build again from that worktree. Asked each
# time, the machine sat at 99 % between the asks (-Q9 12-12, -Q10 12-18).
# The control tower calls this at its checks.
# 🗣️AND A LANDED LANE'S AT ONCE (유저 2027-01-01, -Q17 「그렇게 해도되」;
# the three days of 12-18 stay the law of every other): that day 111
# worktrees held 19.2 GB of build/, C: was down to 9.2 GB and a session
# stopped its tests. A lane landed by its own name goes whole with its
# worktree (lane.sh, clear_the_landed); one laid into a bundle is not the
# bundle's branch, and its worktree stays. So a land calls this as it ends.
# LANDED is: a branch under work/ with commits of its own, each of which the
# trunk holds by its patch, and nothing uncommitted. ⛔Not one with no commit
# of its own — a lane just opened holds all the trunk does.
# What stays: the source, what is not committed, the branch — a build/ is
# made again by the next build there, minutes. And the logs at build/'s
# top: a land's gate writes its red logs there (build/lane-crate-*-red-*.log)
# and a card names them.
#
# ⛔NOT THE TRUNK (the main checkout): the user builds the app there
# (Android Studio, a release build of master) — its build/ is theirs.
# ⛔NOT ONE A RUNNING PROGRAM USES (the method -Q9 and -Q10 were answered
# on): a program run from a build/, the recording app as one, keeps its
# files open — Windows would leave half of the folder and a broken build —
# and a program named with the worktree's path is its work.
# ⚖️「CHANGED」 IS ANY FILE BUT .git, build/'s own among them: a worktree
# whose app was built yesterday is in use, though its source is not.
set -u
list=
[ "${1:-}" = --list ] && list=1
COMMON="$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse \
  --path-format=absolute --git-common-dir 2>/dev/null)" || {
  echo "shed_idle_builds: not in a git checkout" >&2
  exit 2
}
TRUNK="$(cd "$COMMON/.." && pwd)"

# The GB free on the drive that holds $1, whole.
free_gb() {
  df -Pk "$1" 2>/dev/null | awk 'NR == 2 { printf "%d", $4 / 1048576 }'
}

# A path as every process table writes it, in one form: forward slashes,
# lower case, a drive as `c:`.
one_form() {
  tr '\\' '/' | tr '[:upper:]' '[:lower:]' | sed -E 's#^/([a-z])/#\1:/#'
}

# What every running program was started as, a line each, in one form, a
# space after it — so a path that ends one ends before a space.
programs() {
  if command -v powershell.exe >/dev/null 2>&1; then
    powershell.exe -NoProfile -NonInteractive -Command \
      'Get-CimInstance Win32_Process | ForEach-Object { "$($_.ExecutablePath) $($_.CommandLine)" }' \
      | tr -d '\r'
  else
    ps -A -o args=
  fi | one_form | sed 's/$/ /'
}

# Whether a running program names the folder $1 (in one form), or a file in
# it.
names_it() {
  [ -n "$1" ] && printf '%s\n' "$running" \
    | grep -qF -e "$1/" -e "$1 " -e "$1\""
}

# Every worktree but the trunk, a path a line.
worktrees() {
  git -C "$TRUNK" worktree list --porcelain | sed -n 's/^worktree //p' \
    | while IFS= read -r path; do
      command -v cygpath >/dev/null 2>&1 && path="$(cygpath -u "$path")"
      [ "$(cd "$path" 2>/dev/null && pwd)" = "$TRUNK" ] || echo "$path"
    done
}

# Whether the worktree $1 is a lane the trunk holds all of (above, LANDED).
landed() {
  local asked
  case "$(git -C "$1" symbolic-ref -q HEAD)" in
    refs/heads/work/*) ;;
    *) return 1 ;;
  esac
  [ -z "$(git -C "$1" status --porcelain 2>/dev/null)" ] || return 1
  asked="$(git -C "$1" cherry "$(git -C "$TRUNK" rev-parse HEAD)" HEAD 2>/dev/null)" || return 1
  [ -n "$asked" ] && ! grep -q '^+' <<<"$asked"
}

running="$(programs)"
before="$(free_gb "$TRUNK")"
shed=0
held=0
while IFS= read -r tree; do
  [ -d "$tree/build" ] || continue
  # Nothing in build/ but its logs: nothing to take.
  # With a stroke after it: it may be a link to another drive (lane.sh,
  # build_stands_apart), which find reads none of by its name alone.
  [ -n "$(find "$tree/build/" -mindepth 1 -maxdepth 1 \
    ! \( -type f -name '*.log' \) -print -quit 2>/dev/null)" ] || continue
  [ -z "$(find "$tree" "$tree/build/" -path "$tree/.git" -prune -o -type f -mtime -3 \
    -print -quit 2>/dev/null)" ] || landed "$tree" || continue
  # As bash writes it, and as Windows does (/tmp is not where Windows has
  # it).
  if names_it "$(printf '%s' "$tree" | one_form)" \
    || names_it "$(cygpath -m "$tree" 2>/dev/null | one_form)"; then
    echo "shed_idle_builds: ${tree##*/} — a running program uses it, kept"
    continue
  fi
  if [ -n "$list" ]; then
    echo "shed_idle_builds: ${tree##*/} — its build/ would go"
    continue
  fi
  find "$tree/build/" -mindepth 1 -maxdepth 1 ! \( -type f -name '*.log' \) \
    -exec rm -rf {} + 2>/dev/null
  if [ -n "$(find "$tree/build/" -mindepth 1 -maxdepth 1 \
    ! \( -type f -name '*.log' \) -print -quit 2>/dev/null)" ]; then
    echo "shed_idle_builds: ⚠️${tree##*/} — its build/ did not go whole (a file of it held open?)"
    held=$((held + 1))
  else
    echo "shed_idle_builds: ${tree##*/} — its build/ went"
    shed=$((shed + 1))
  fi
done < <(worktrees)
[ -n "$list" ] && exit 0
echo "shed_idle_builds: $shed build/ folder(s) went —" \
  "the drive had $before GB free, $(free_gb "$TRUNK") GB now"
[ "$held" -eq 0 ]
