#!/usr/bin/env bash
# THE BAKE — what DXC makes of all the app compiles ahead, for every shader
# model a device may compile for, laid beside the engine of each Windows
# build in build/ (rust/src/platform/windows.rs, `baked_beside_engine`).
#
#   bash tool/bake_dxil.sh
#   bash tool/bake_dxil.sh here [<checkout>]
#
# Run by tool/release_build.sh after `flutter build windows`; by hand after
# one too. Each model is a run of tool/bake_dxil_test.dart of its own: the
# app has one engine, and a model is said before it opens.
#
# HERE — for the builds a hand makes on this machine: what the app compiles
# ahead, for this machine's own shader model, and what this machine's driver
# makes of each pipeline, kept in build/shaders_here of the checkout such
# builds are made in — the trunk's, where none is said. windows/CMakeLists.txt
# lays that folder where a release's bake lies, so such a build finds its
# shaders by the one law (`baked_beside_engine`).
#   🗣️유저 2026-12-25 (the-first-launch-of-a-build-waits-longer-and-longer):
# the first launch of the app they had built that day stood 48 s behind its
# wait window, and it had no dxil folder at all — only a release is baked for
# as it is built (관제, the card's 17:24: 「유저는 매일 스스로 지은 앱을 켠다」,
# 「유저가 손으로 할 일이 없어야 한다」).
#   ⇒ Run after a landing, from a worktree at the trunk's tip — ⛔not from the
# trunk's own checkout, whose flutter is the user's. What was kept before is
# handed back as an engine compiles, so only what changed is compiled; one
# whose sources were baked for already is no run at all.
#   ⛔NOT IN THE MACHINE'S FOLDER (%LOCALAPPDATA%\anicel, tool/machine_folder.sh):
# what a session of the Claude app writes there lands in that app's own copy
# of the folder, which no app the user starts sees (measured 2026-12-25).
#
# 🗣️유저 2026-12-03 (the-wait-window-stands-seven-seconds-on-the-surface-Q3,
# 「윈도 빌드에 DXIL 을 구워 넣는다」).
#
# ⚖️EVERY MODEL, NO CEILING (브러시/렌더링 12-03, the card's 16:48): the same
# HLSL compiled for 6.0 or 6.5 ran the composite 9–14% slower than for 6.7
# or 6.8, so a device reads what it compiles for its own model. 6.0 to 6.8:
# the OS's D3D12 runtime says no more than 6.8 to this machine's GPU or to
# WARP, and an engine compiles for no more than its device says — a device
# that says 6.9 compiles its own, as every device did before the bake.

#
# 🚨A MODEL THAT FAILS SAYS HOW ITS TEST PROCESS ENDED: on Windows
# `flutter test` passes that process's exit code over
# (flutter_tools, test/flutter_tester_device.dart, `finished`), so one that
# crashed reads as 「No tests were found」 and 79. Round 1113's ARM64 build
# stopped so twice, and what had ended — 0xC0000409, the process's own
# abort — was in the verbose log alone (card
# the-arm64-bake-ends-before-its-test-does, 2026-12-22). So each model's
# verbose log is kept beside its folder, and a failure shows its end.

models='60 61 62 63 64 65 66 67 68'

# One run of the bake: for shader model $1 — `own`, the device's —, kept in
# the folder $2, what the run said in $3. With a bake laid beside a build in
# $4, the run asks whether that bake answers it all instead.
bake_for() {
  local model="$1" into="$2" said="$3" laid="${4:-}" code ended
  [ "$model" = own ] && model=
  ANICEL_BAKE_MODEL=$model ANICEL_BAKE_INTO="$into" ANICEL_BAKE_LAID="$laid" \
    bash tool/run.sh test_queue flutter test tool/bake_dxil_test.dart -v 2>&1 \
    | tee "$said" | grep -a --line-buffered '^test_queue:'
  code=${PIPESTATUS[0]}
  [ "$code" = 0 ] && return 0
  tail -n 60 "$said"
  ended=$(sed -n 's/.*flutter_tester process at pid .* exited with code=\(-\{0,1\}[0-9]*\).*/\1/p' "$said" | tail -n 1)
  [ -n "$ended" ] && ended=$(printf '0x%08X' $((ended & 0xFFFFFFFF)))
  echo "::error::the bake for shader model $1 ended $code, its test process ${ended:-unsaid}"
  exit "$code"
}

if [ "${1:-}" = here ]; then
  checkout="${2:-$(cd "$(git rev-parse --path-format=absolute --git-common-dir)/.." && pwd)}"
  kept="$checkout/build/shaders_here"
  # What the shaders and the app's list of them are made of.
  of=$(git rev-parse HEAD:packages/gpu_engine HEAD:lib/src/native HEAD:tool/bake_dxil_test.dart) || exit $?
  if [ -d "$kept" ] && [ "$(cat "$kept.of" 2>/dev/null)" = "$of" ]; then
    echo "bake: $kept holds these sources' already"
    exit 0
  fi
  rm -f "$kept.of"
  mkdir -p "$kept" build || exit $?
  # A file handed back is touched as it is read (compile_cache.rs,
  # `read_kept`): what is older than this run is of no shader the app has.
  started=$(mktemp build/bake_here.XXXXXX) || exit $?
  trap 'rm -f "$started"' EXIT
  bake_for own "$(cd "$kept" && (pwd -W 2>/dev/null || pwd))" build/bake_here.log
  find "$kept" -type f ! -newer "$started" -delete
  printf '%s\n' "$of" > "$kept.of"
  echo "bake: $(ls "$kept" | wc -l) files, $(du -sh "$kept" | cut -f1) in $kept"
  exit 0
fi

releases=$(ls -d build/windows/*/runner/Release 2>/dev/null)
if [ -z "$releases" ]; then
  echo "::error::no Windows build under build/windows to bake for"
  exit 1
fi

bake=build/dxil_bake
rm -rf "$bake"
for model in $models; do
  mkdir -p "$bake/$model"
  into=$(cd "$bake/$model" && pwd -W 2>/dev/null || pwd)
  echo "bake: shader model $model"
  bake_for "$model" "$into" "$bake/$model.log"
  echo "bake: $(ls "$bake/$model"/*.dxil | wc -l) files for shader model $model"
done

for release in $releases; do
  rm -rf "$release/dxil"
  mkdir -p "$release/dxil"
  for model in $models; do
    cp "$bake/$model"/*.dxil "$release/dxil/" || exit $?
  done
  echo "bake: $(ls "$release/dxil" | wc -l) files, $(du -sh "$release/dxil" | cut -f1) in $release/dxil"
done

# 🚨WHAT LIES BESIDE THE BUILD ANSWERS ALL THE APP ASKS, or the build is red:
# a bake that lacks one shader was green, and every device made that one
# behind its wait window (관제 2026-12-31, card
# a-windows-release-says-its-bake-holds-all-the-app-asks). Asked by the list
# run once more over what was laid, not by counting files: a file of another
# name would fill the gap.
for release in $releases; do
  laid=$(cd "$release/dxil" && (pwd -W 2>/dev/null || pwd))
  for model in $models; do
    mkdir -p "$bake/$model.again"
    into=$(cd "$bake/$model.again" && (pwd -W 2>/dev/null || pwd))
    bake_for "$model" "$into" "$bake/$model.again.log" "$laid"
    rm -rf "$bake/$model.again"
    echo "bake: $release/dxil answers all the app asks for shader model $model"
  done
done
