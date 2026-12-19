#!/usr/bin/env bash
# THE ENGINE'S FILES READ AS OLD AS THE BUILD THEY WERE KEPT WITH — run by
# .github/actions/rust-engine right after it restores the hook's target
# folder (a Linux shard's `restore`, the engine-target job's `keep`).
#
#   bash tool/engine_target_times.sh
#
# 🚨WHY (card ci-shards-build-the-engine-cold, 보드/인프라 2026-12-05). With
# the folder restored, the Linux shards of bundle PRs 1500, 1501 and 1505
# still spent 43-71 s between their first batch's start and its first file
# loading, where every batch after it took a second: the job's first
# `flutter test` built the engine's crates again. A checkout writes every
# file at the time it was checked out; cargo reads a path crate's files as
# changed when they are newer than its build — and wgpu-hal's (vendor/, a
# build script that names no file to watch) as changed when its newest
# file's time is any other than it was, older too. 🔬On the main PC (debug,
# a copy of master 278c9eaf3 in a target folder of its own): every file new
# built 38 crates again in 152 s, wgpu-hal taking wgpu-core and wgpu with
# it; a change to the core alone built 1 in 12 s; every file merely set back
# built wgpu-hal's 5 in 54-82 s.
# So the folder keeps what its build read, a file's sha256 a line
# (engine-sources.sha256), and a file that reads the same is given one fixed
# time, older than any build — the time the kept build saw it at. A file
# that reads otherwise keeps its checkout's time, newer than any build, and
# its crate is built again, as it must be.
# ⛔BY WHAT A FILE READS, NEVER BY A TIME: a commit's time can be older than
# a build that did not hold it — a land made before the push whose bundle
# came after — and cargo would take the folder's engine for this one's.
# The list is the files the cache key hashes (hook/ and rust/, but the
# target folders) as this checkout has them, written before the build — the
# job's build reads exactly these, so a kept folder holds the list its own
# build read. A shard's list goes nowhere: its folder is not kept.
# ⚠️A folder kept before this lists nothing, and the next one built
# wgpu-hal at its checkout's time: the second master push after this lands
# is the first whose folder the shards take as they should.
# 🧪Run by hand the same night on the main PC — a copy of master 278c9eaf3,
# a target folder of its own, crates compiled by each build: a first kept
# folder with no list, 133 (cold); the next keep, one core file changed, 5
# (wgpu-hal's time moving once, and the core); then shards from that
# folder: the same files, 0 (4 s); another core change, 1; a native crate's
# change as well, 2 — and the same shard without this step, 38.
set -eu
folder=packages/gpu_engine/rust/target-hook
list="$folder/engine-sources.sha256"
kept_at='2000-01-01 00:00:00 UTC'
if [ -f "$list" ]; then
  same="$(sha256sum --check "$list" 2>/dev/null | sed -n 's/: OK$//p')"
  [ -z "$same" ] || printf '%s\n' "$same" | xargs -d '\n' touch -d "$kept_at"
  echo "engine_target_times: $(printf '%s' "$same" | grep -c .) of $(wc -l < "$list") files read as the kept build read them"
elif [ -d "$folder" ]; then
  echo "engine_target_times: the kept folder lists no files — the engine's crates are built again"
else
  # ⚖️APART FROM A FOLDER WITH NO LIST (card ci-shards-build-the-engine-
  # cold, 보드/인프라 2026-12-18): this said 「lists no files」 when nothing
  # was restored at all, and the check of 12-17 could not tell a kept
  # folder gone wrong from no folder of that lock.
  echo "engine_target_times: no folder was kept for this toolchain — the engine is built from cold"
fi
mkdir -p "$folder"
find packages/gpu_engine/hook packages/gpu_engine/rust \
  -path 'packages/gpu_engine/rust/target*' -prune -o -type f -print \
  | LC_ALL=C sort | xargs -d '\n' sha256sum > "$list.new"
mv "$list.new" "$list"
