#!/usr/bin/env bash
# A FLOOR UNDER A FOLDER OF BUILDS — in a cargo target folder each crate
# keeps its last builds, and the rest goes.
#
#   bash tool/build_floor.sh <target folder>
#
# Sourced by tool/cargo_turn.sh, which lays it on the shared target before
# a holder gives the turn back (floor_target); run by ci.yml's
# engine-target job on the hook folder it keeps. Either says what went,
# with the size of the folders of builds before and after, on its error
# stream.
#
# 🚨A FLOOR UNDER EVERY FOLDER OF BUILDS (관제 2026-11-14 07:09 · 08:35,
# card the-shared-crate-target-never-shrinks-itself): before a holder gives
# the shared target's turn back (tool/cargo_turn.sh), each folder of
# builds — a profile's `deps` and `examples`,
# the host's and every target's — keeps each crate's last 3 builds, one
# hash being one build, and the rest goes with its `.fingerprint`. Nothing
# took them out: the crate folder filled C: to 99 % on 11-08, 11-12 and
# 11-14, and each time someone ran `cargo clean` by hand — that day 16.5 GB
# in two days, 6.5 GB of it test binaries' pdbs, three of the engine's
# 150–163 MB each an hour. What the holder just built is the newest, and
# stays; a crate with a build or two is not touched; `build/` and the hook's
# `copies/` are not either. Counted per crate, as the hook keeps its copies
# (hook/shared_copies.dart, kKeptCopies): only the builds made per checkout
# overflow, and a toolchain's whole old set goes by the same law.
# ⚖️「LAST」 IS WHEN IT WAS BUILT, chosen knowingly: when a build was last
# READ cannot be told here — on Windows every look at a file through
# bash's `stat` or `find` makes its read time now (measured that day: old,
# then now, on the next look), so the floor's own look would make every
# build just used. A build a checkout keeps running unchanged goes first
# then, and costs that checkout one build.
# ⚠️A TEST BINARY'S PDB GOES WITH IT: a dump from a binary past the floor
# cannot be read after. Copy the pdb out before the next turn to keep it.
# 🆕A BUILD THAT RUNS KEEPS ONE (관제 2026-11-26 19:58, card
# the-main-pc-c-drive-keeps-filling-up): eight of a test binary were still
# too many — a dev clean's 5.4 GB came back in two and a half hours, C: at
# 18 GB that evening, one binary and its pdb ~400 MB a build (21 builds of
# gpu_engine_core's tests, 16 of fx_plugin's). So a build with a file that
# runs — `<crate>-<hash>.exe`, or `<crate>-<hash>` with no extension off
# Windows — keeps only its crate's newest, and does not count against the
# three a library keeps. What the holder just ran is that newest; another
# checkout's binary costs it a link on its next run. The holder says what
# went, with the size of the folders of builds before and after.
# 🗣️THREE, NOT EIGHT (유저 2026-12-18, card the-main-pc-c-drive-keeps-
# filling-up-Q12 「둘 다」): that evening the main PC's two folders held
# 27.5 GB (15.1 the crate folder's, 12.4 the hook's), up from 22.6 on
# 12-08, with C: at 7.6 GB free — and no crate past its eight: the floor
# held, and eight was the number that let them grow. Of the folders of
# builds' 23.6 GB (17 folders, read by each build's time that night) the
# builds past each crate's third were 5.7 GB. The cost, not measured: a
# crate whose build three others pushed out is built again by the checkout
# that comes back to it.
# 🆕THE FOLDER CI KEEPS, BY THE SAME CODE (card ci-shards-build-the-engine-
# cold, 보드/인프라 2026-12-18 for 관제): a master push's keep job builds
# into the newest kept hook folder of the same toolchain, and nothing took a
# build out of it — over one lock the kept folder grew 257 → 271 → 285 MB
# (compressed, 12-14 to 12-17, every engine change leaving its old build),
# and only a lock change, which restored nothing, began it again. Once a
# lock change restores the folder too, nothing would. So the job lays this
# floor before its cache is saved. 「Last」 reads the same there: the cache
# keeps each file's time, and a build of this job's is now.
#
# ⚠️No `set -u`: the Mac's bash 3.2 calls an empty "$@" unbound.

# The builds each crate keeps in a folder of builds (the head: A FLOOR).
KEPT_BUILDS=3
# The builds that run each crate keeps (the head: A BUILD THAT RUNS).
KEPT_RUNNABLE=1
# Who says what went: the script that laid the floor.
FLOOR_WHO="${FLOOR_WHO:-build_floor}"

# When each file in the folder $1 was built, and its name, a line each.
built_in() {
  find "$1" -maxdepth 1 -type f -printf '%T@ %f\n' 2>/dev/null \
    || (cd "$1" && stat -f '%m %N' -- * 2>/dev/null)  # the Mac's find has no -printf
}

# The hashes of the folder of builds $1 past each crate's last KEPT_BUILDS,
# and its builds that run past its last KEPT_RUNNABLE.
# The dep-info names a build's crate as it is (a library's files are
# lib<crate>); a build without one goes by its own name, and so is only
# ever kept.
builds_past_the_floor() {
  built_in "$1" | awk '
    match($2, /-[0-9a-f]{16}(\.|$)/) {
      hash = substr($2, RSTART + 1, 16)
      rest = substr($2, RSTART + 17)
      if ($1 > built[hash]) built[hash] = $1
      if (rest == ".d" || !(hash in crate))
        crate[hash] = substr($2, 1, RSTART - 1)
      if (rest == "" || rest == ".exe") runs[hash] = 1
    }
    END {
      for (hash in built) print crate[hash], built[hash], hash, (hash in runs)
    }
  ' | LC_ALL=C sort -k1,1 -k2,2nr \
    | awk -v keep="$KEPT_BUILDS" -v keep_runs="$KEPT_RUNNABLE" '
    $1 != crate { crate = $1; kept = 0; ran = 0 }
    $4 && ++ran > keep_runs { print $3; next }
    ++kept > keep { print $3 }
  '
}

# Runs $2… with every folder of builds of the target folder $1 after it: a
# profile's `deps` and `examples`, the host's and every target's.
with_folders_of_builds() {
  local target="$1"
  shift
  "$@" "$target"/*/deps "$target"/*/examples \
    "$target"/*/*/deps "$target"/*/*/examples
}

# The size of the folders $@ together, in MB.
megabytes_of() {
  du -sk "$@" 2>/dev/null | awk '{ s += $1 } END { printf "%d", s / 1024 }'
}

# Lays the floor in each of the folders $@, and says what it took out.
floor_folders() {
  local folder hash before gone=0
  for folder in "$@"; do
    [ -d "$folder" ] || continue
    for hash in $(builds_past_the_floor "$folder"); do
      # Only when something goes: a look at every folder is seconds.
      [ "$gone" -gt 0 ] || before="$(megabytes_of "$@")"
      rm -f "$folder"/*-"$hash" "$folder"/*-"$hash".*
      rm -rf "${folder%/*}/.fingerprint"/*-"$hash"
      gone=$((gone + 1))
    done
  done
  [ "$gone" -gt 0 ] || return 0
  echo "$FLOOR_WHO: the floor took $gone build(s) out —" \
    "$before MB → $(megabytes_of "$@") MB in its folders of builds" >&2
}

# Lays the floor in every folder of builds of the target folder $1.
floor_target() { with_folders_of_builds "$1" floor_folders; }

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  [ -d "${1:-}" ] || {
    echo "build_floor: name a cargo target folder — bash tool/build_floor.sh <folder>" >&2
    exit 2
  }
  floor_target "$1"
fi
