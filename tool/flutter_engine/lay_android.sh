#!/usr/bin/env bash
# Lays one baked mode of Anicel's Flutter Android engine into the Maven
# repository the app's Gradle build takes it from (android/build.gradle.kts).
#
#   bash tool/flutter_engine/lay_android.sh <engine out> <flutter sdk> <maven root>
#
#   <engine out>   a baked out folder of one ABI and mode (android_release_arm64,
#                  android_debug, android_release_x64, …) — its root holds
#                  flutter_embedding_<mode>.jar/.pom and that ABI's
#                  <abi>_<mode>.jar/.pom (armeabi_v7a · arm64_v8a · x86_64)
#   <flutter sdk>  the SDK the app is built with: its bin/cache/engine.stamp
#                  names the engine the patches sit on
#   <maven root>   the repository: <Dropbox>/anicel-flutter-engine/maven on
#                  the machines that build the app (the Gradle block says why)
#
# 🗣️관제 2026-11-24 00:32 (card the-galaxy-tab-canvas-went-slow-on-build-1095):
# the patched engine is laid under A NAME OF ITS OWN,
# 1.0.0-<engine.stamp>-anicel.<patch>, never the stock coordinates — with
# those, the stock jar a Gradle cache already holds could win without a
# word; with its own, a build that finds no patched engine fails by name.
# The patch number is the one line of tool/flutter_engine/android_patch,
# read here and by the Gradle block alike.
#
# ⚠️The baked poms name the engine's commit (args.gn engine_version), not
# the stamp the SDK asks by — so the version is written over, in the pom's
# text and in the file names, and nothing else of the pom changes (the
# embedding's androidx dependencies are the stock ones: the patch is Java
# and C++ only).
#
# A bake is laid whole or not at all: both its modules are found before
# either is laid, and each is written beside its place and renamed in, so
# a synced folder never shows another machine half a module.
set -euo pipefail

if [ $# -ne 3 ]; then
  echo "usage: lay_android.sh <engine out> <flutter sdk> <maven root>" >&2
  exit 2
fi
out=$1
sdk=$2
root=$3
here=$(cd "$(dirname "$0")" && pwd)

patch=$(tr -d '[:space:]' < "$here/android_patch")
stamp=$(tr -d '[:space:]' < "$sdk/bin/cache/engine.stamp")
version="1.0.0-$stamp-anicel.$patch"

# 🗣️관제 2026-11-24 15:0x (card every-platform-knows-the-screen-was-read):
# the rename is tried again for a while before the lay dies. On the 0008
# bake (2026-11-24) it was refused, Permission denied, on arm64's and arm's
# library just copied into the Dropbox folder, and went through when the
# lay was run again — a run nobody should have to remember. One the tries
# do not get through dies naming who holds the folder, as far as this side
# of the mount can see.
tries=${LAY_TRIES:-10}
pause=${LAY_PAUSE:-3}
rename_in() { # <beside> <place>
  local try why
  why=$(mktemp)
  for ((try = 1; try <= tries; try++)); do
    mv "$1" "$2" 2> "$why" && { rm -f "$why"; return 0; }
    [ "$try" -lt "$tries" ] && sleep "$pause"
  done
  echo "lay_android: $1 could not be renamed to $2 in $tries tries:" \
    "$(cat "$why")" >&2
  rm -f "$why"
  local holders
  holders=$(lsof +D "$1" 2> /dev/null | tail -n +2 || true)
  if [ -n "$holders" ]; then
    echo "lay_android: it is held by:" >&2
    echo "$holders" >&2
  else
    echo "lay_android: no process on this side holds it — on a Windows" \
      "drive the holder is a Windows process (Resource Monitor's" \
      "Associated Handles names it); the folder is left as it is" >&2
  fi
  exit 1
}

poms=()
for pom in "$out"/flutter_embedding_*.pom "$out"/armeabi_v7a_*.pom \
  "$out"/arm64_v8a_*.pom "$out"/x86_64_*.pom; do
  [ -f "$pom" ] || continue
  name=$(basename "$pom" .pom)
  if [ ! -f "$out/$name.jar" ]; then
    echo "lay_android: $pom has no $name.jar beside it" >&2
    exit 1
  fi
  if ! grep -q '<version>1\.0\.0-[^<]*</version>' "$pom"; then
    echo "lay_android: $pom names no engine version" >&2
    exit 1
  fi
  poms+=("$pom")
done
if [ "${#poms[@]}" -ne 2 ]; then
  echo "lay_android: $out held ${#poms[@]} of the two a bake is" \
    "(flutter_embedding_<mode> and one <abi>_<mode>) — nothing laid" >&2
  exit 1
fi

for pom in "${poms[@]}"; do
  name=$(basename "$pom" .pom)
  jar="$out/$name.jar"
  baked=$(sed -n 's:.*<version>\(1\.0\.0-[^<]*\)</version>.*:\1:p' "$pom" |
    head -n 1)
  place="$root/io/flutter/$name/$version"
  beside="$place.laying"
  rm -rf "$beside"
  mkdir -p "$beside"
  sed "s:<version>$baked</version>:<version>$version</version>:" "$pom" \
    > "$beside/$name-$version.pom"
  cp "$jar" "$beside/$name-$version.jar"
  rm -rf "$place"
  rename_in "$beside" "$place"
  echo "laid io.flutter:$name:$version"
done
