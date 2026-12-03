#!/usr/bin/env bash
# THE BAKE — what DXC makes of all the app compiles ahead, for every shader
# model a device may compile for, laid beside the engine of each Windows
# build in build/ (rust/src/platform/windows.rs, `baked_beside_engine`).
#
#   bash tool/bake_dxil.sh
#
# Run by tool/release_build.sh after `flutter build windows`; by hand after
# one too. Each model is a run of tool/bake_dxil_test.dart of its own: the
# app has one engine, and a model is said before it opens.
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

models='60 61 62 63 64 65 66 67 68'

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
  ANICEL_BAKE_MODEL=$model ANICEL_BAKE_INTO="$into" \
    bash tool/run.sh test_queue flutter test tool/bake_dxil_test.dart || exit $?
done

for release in $releases; do
  rm -rf "$release/dxil"
  mkdir -p "$release/dxil"
  for model in $models; do
    cp "$bake/$model"/*.dxil "$release/dxil/" || exit $?
  done
  echo "bake: $(ls "$release/dxil" | wc -l) files, $(du -sh "$release/dxil" | cut -f1) in $release/dxil"
done
