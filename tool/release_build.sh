#!/usr/bin/env bash
# Builds one platform of a release: `flutter build <platform> --release`
# with the round's number and the commit it is cut from stamped in.
#
#   bash tool/release_build.sh <platform> <build number> [more flutter args]
#
# 🗣️I-139-Q5 (유저 2026-10-28): the feedback forms' Build field reads
# 「빌드 번호 + 커밋」, and 「배포할때도 같은 방식으로 통일하고싶음」 — so the
# number and the commit are stamped HERE, by every place a release is built:
# app-stores.yml (iOS, Mac App Store), macos-developer-id.yml, linux-release.yml,
# windows-arm64-release.yml, and the control tower's Windows · Play bundle round. The
# app reads them back in lib/src/core/build_stamp.dart;
# every_release_build_is_stamped_one_way_test reads both sides.
#
# ⚠️No `set -u`: the Mac's bash 3.2 calls an empty "$@" unbound.

# The usage statistics' Aptabase App Key (I-70), `A-EU-…` or `A-US-…`. It
# ships inside every build that sends, as any analytics key does, so it is
# written here rather than kept secret (the user made the app, EU region,
# 2026-10-29). The app reads it back in
# lib/src/services/usage_stats/aptabase_client.dart; a build made anywhere
# but here (the IDE, Android Studio, a test) has none, and sends nothing.
aptabase_app_key='A-EU-1462843916'

platform=$1
number=$2
shift 2

case "$number" in
  ''|*[!0-9]*)
    echo "::error::build number must be digits, got '$number'"
    exit 1
    ;;
esac
commit=$(git rev-parse --short=7 HEAD) || exit 1
echo "build number: $number, commit: $commit"

# 🗣️THE BUILD STANDS FIRST (유저 10-22, tests-crowd-the-machine-Q18 「빌드는
# 애초에 대기열 끝에 안 서고 제일 앞으로 끼워넣게」): while it runs, a build
# lays this mark in its checkout, and the machine's line (tool/test_queue.dart,
# aReleaseBuildRunsIn) and the shared cargo target's turn (tool/cargo_turn.sh)
# put the checkout's runs at their head — the DXIL bake's `flutter test`s and
# the engine hook's cargo. ↩️The law reached the build's wide check alone:
# round 1109's Windows build took eight minutes, and its bake then waited in
# the line for about seventy behind the lanes' runs (관제 12-14, card
# a-build-round-spends-hours-waiting-not-building ①). The mark goes when the
# build ends; one a killed build leaves stands three hours at most.
mkdir -p build && date +%s > build/.release-build
trap 'rm -f build/.release-build' EXIT

# 🗣️gpu-engine-feasibility-Q2 (유저 2026-11-05): Android ships for 64-bit
# devices only — android/abis names the ABIs, and android/app/build.gradle.kts
# says why its filter and this are both needed. Left to itself flutter compiles
# the app and the engine for 32-bit ARM as well.
if [ "$platform" = appbundle ] || [ "$platform" = apk ]; then
  set -- --target-platform "$(tr -d '\r\n' < android/abis |
    sed 's/arm64-v8a/android-arm64/; s/x86_64/android-x64/; s/ /,/g')" "$@"
fi

flutter build "$platform" --release \
  --build-number="$number" \
  --dart-define=ANICEL_BUILD="$number" \
  --dart-define=ANICEL_COMMIT="$commit" \
  --dart-define=ANICEL_APTABASE_KEY="$aptabase_app_key" \
  "$@" || exit $?

# 🗣️유저 2026-12-03 (the-wait-window-stands-seven-seconds-on-the-surface-Q3,
# 「윈도 빌드에 DXIL 을 구워 넣는다」): every Windows build, wherever it is
# made, carries what DXC makes of all the app compiles ahead.
if [ "$platform" = windows ]; then
  bash tool/bake_dxil.sh || exit $?
fi
