# Sourced, not run: what an exe built from a tool/ entry is made of.
# Read by `tool/session_hooks/board_up.sh` (the board's two exes) and
# `tool/run.sh` (any tool, built once per machine).
#
# ⚠️ONE READER FOR 「이 exe 가 이 소스인가」 -- this file, used for every
# binary AND by the board server itself, which compares the same copy to
# decide whether a refresh should bring new code. A BYTE COPY, not a hash:
# the server has no hashing package and this needs no maintaining, and the
# copy doubles as 「what this exe was built from」 if anyone ever has to look.
# 🚨★★★AN EXE IS MADE OF MORE THAN ITS ENTRY FILE (#1434).
# ⛔This compared the entry file ALONE, so a change to `board_model.dart` --
# which BOTH board binaries compile in -- rebuilt neither. 🧪#1433 changed
# only the model and board_server.exe went on serving the previous one;
# nothing anywhere would have noticed.
# 🆕EVERY LEVEL, NOT ONE (2026-10-18, card tests-crowd-the-machine). One
# level was the whole graph only for the two board exes, and `board_door.dart`
# had to promise to import nothing of ours to keep it so. The third reader,
# `tool/run.sh`, builds any tool — and `board_ack` imports `board_check`,
# which imports `board_model`. The imports are followed until nothing new
# turns up: the same answer for the two board exes, the right one for the
# rest. DERIVED, not listed -- a listed name is a word somebody has to
# remember.
# ⛔THE SAME RULE LIVES IN board_server.dart (`sourcesOfEntry`), because the
# server compares this stamp itself between hook runs. Change both or
# neither. ⚠️That includes the ORDER: `LC_ALL=C` sorts by byte, as Dart's
# `sort` does by code unit — a collation that ignores `_` would put the same
# files in another order, and the server would relaunch on every request.
# 🚨AND THE STAMP HAS A NEW NAME (.srcs). `.src` held a copy of the ENTRY
# file; this holds the concatenation. They cannot share a path: the writer
# (board_up.sh) and the reader (the repo) cannot land in the same instant,
# and I proved it by taking the live board down -- the old exe found the
# concatenation different on every request and exited every time.
# 🚨NO PROGRAM IS STARTED TO ASK IT (2026-12-25, card fewer-programs-start-
# while-a-game-is-up): `tool/run.sh` pays this on every call and board_up.sh
# twice at every turn's end, and on Windows a `$( )` and each side of a pipe
# is a bash.exe of its own beside the program it is for. One call of a tool
# started 17 beside the tool, nearly all of them here, and starts 2; the
# shell reads the files itself now, in blocks (`whole`). ↩️It was one awk, a cat and a cmp (2026-10-18), and a
# loop of grep · sed · sort before that.

# whole <file>: its bytes → WHOLE; 1 when there is no such file. ⚠️In blocks:
# `read` up to a delimiter takes a file a hundred bytes at a time here —
# 0.4 s for board_server.dart, where this takes 6 ms. The Mac's bash 3.2 has
# no `-N`, and reads the other way at no such price.
whole() {
  local LC_ALL=C part
  WHOLE=
  [ -f "$1" ] || return 1
  if [ "${BASH_VERSINFO[0]}" -lt 5 ]; then
    IFS= read -r -d '' WHOLE < "$1"
    return 0
  fi
  while IFS= read -r -N 65536 part || [ -n "$part" ]; do WHOLE+=$part; done < "$1"
}

# stamp_of <entry>: the files it is made of, sorted by byte → SOURCES, and
# their bytes in that order → STAMP. The files are in the entry's folder (an
# import with a `/` in it is not one of ours here), and the folder of an entry
# with no folder is `.`.
stamp_of() {
  local LC_ALL=C dir="${1%/*}" i=0 j line path text
  local import="^import '([A-Za-z0-9_]+\.dart)'" bodies
  [ "$dir" != "$1" ] || dir=.
  SOURCES=("$1") bodies=()
  while [ "$i" -lt "${#SOURCES[@]}" ]; do
    whole "${SOURCES[i]}"
    bodies[i]=$WHOLE
    set -f
    local IFS=$'\n'
    for line in $WHOLE; do
      [[ $line == import* && $line =~ $import ]] || continue
      path="$dir/${BASH_REMATCH[1]}"
      case "$IFS${SOURCES[*]}$IFS" in
        *"$IFS$path$IFS"*) ;;
        *) SOURCES+=("$path") ;;
      esac
    done
    unset IFS
    set +f
    i=$((i + 1))
  done
  for ((i = 1; i < ${#SOURCES[@]}; i++)); do
    path=${SOURCES[i]} text=${bodies[i]}
    for ((j = i; j > 0; j--)); do
      [[ ${SOURCES[j - 1]} > $path ]] || break
      SOURCES[j]=${SOURCES[j - 1]} bodies[j]=${bodies[j - 1]}
    done
    SOURCES[j]=$path bodies[j]=$text
  done
  STAMP=
  for text in "${bodies[@]}"; do STAMP+=$text; done
}

# built_from <entry> <record>: whether the record is what the entry is made of
# now. A record is a STAMP, written as it is: `printf '%s' "$STAMP"`.
built_from() { [ -f "$2" ] && stamp_of "$1" && whole "$2" && [ "$STAMP" = "$WHOLE" ]; }

# folder_of <folder>: it → FOLDER, whole and as Windows spells it where there
# is Windows: what is handed it is not always bash, and PowerShell and git
# cannot read `/c/…`. Here for the two that ask the rest of this file, and
# ask with no program: `pwd -W` says it on a `$( )` only.
folder_of() {
  local back="$PWD"
  CDPATH= cd -- "$1" 2>/dev/null || return 1
  FOLDER="$PWD"
  case "$OSTYPE:$FOLDER" in
    msys*:/[A-Za-z]/* | cygwin*:/[A-Za-z]/*)
      FOLDER="${FOLDER:1:1}:${FOLDER:2}"
      FOLDER="${FOLDER^}" ;;
    msys*) FOLDER="$(pwd -W)" ;;
  esac
  cd -- "$back" || return 1
}
