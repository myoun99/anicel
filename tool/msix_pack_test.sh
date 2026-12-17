#!/usr/bin/env bash
# What tool/msix_pack.sh packs, read back out of the package — run by hand;
# the suite spawns no process (tests_do_not_race_the_code_test), and the
# script's words are pinned there (the_store_package_is_the_windows_build_
# test).
#
# Stand-in builds for x64 and arm64 in a scratch checkout, packed by this
# machine's Windows SDK as the round packs them, and each package's
# manifest and executable read out of its .msix. 검증/메인PC 12-16 (card
# the-windows-arm64-build-ships-an-msix-for-the-store): the script with its
# architecture argument dropped (`arch=x64`) or the value written in
# (`s|@ARCH@|x64|`) passed every pin — only the ARM64 workflow's read-back
# would have stopped it.
#
# usage: bash tool/msix_pack_test.sh      (needs the Windows SDK)
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/msix-pack.XXXXXX")" || exit 2
trap 'rm -rf "$TMP"' EXIT
TAR=/c/Windows/System32/tar.exe
pass=0; fail=0
check() { # what it says, then the command that says it
  local name="$1"; shift
  if "$@"; then pass=$((pass+1)); echo "ok    $name"
  else fail=$((fail+1)); echo "FAIL  $name"; fi
}

CO="$TMP/checkout"
mkdir -p "$CO/windows"
cp -r "$HERE/windows/msix" "$CO/windows/" || exit 2
for arch in x64 arm64; do
  mkdir -p "$CO/build/windows/$arch/runner/Release"
  printf '%s stand-in\n' "$arch" \
    > "$CO/build/windows/$arch/runner/Release/Anicel.exe"
done
pack() { # number, architecture → its exit
  ( cd "$CO" && bash "$HERE/tool/msix_pack.sh" "$@" ) \
    > "$TMP/pack-${2:-x64}.log" 2>&1
}
inside() { # package, a file in it → the file's text
  ( cd "$(dirname "$1")" && "$TAR" -xOf "$(basename "$1")" "$2" ) 2>/dev/null
}
X64="$CO/build/windows/msix/Anicel.msix"
ARM="$CO/build/windows/msix-arm64/Anicel.msix"

pack 1120 x64; x64_exit=$?
pack 1120 arm64; arm_exit=$?
packed() { [ "$1" = 0 ] && [ -f "$2" ]; }
check "the x64 build packs, where the round reads it" packed "$x64_exit" "$X64"
check "the arm64 build packs, beside it" packed "$arm_exit" "$ARM"
[ "$x64_exit$arm_exit" = 00 ] || { cat "$TMP"/pack-*.log; }

inside "$X64" AppxManifest.xml > "$TMP/x64.xml"
inside "$ARM" AppxManifest.xml > "$TMP/arm64.xml"
says() { grep -q "$2" "$1"; }
check "the x64 package says x64" says "$TMP/x64.xml" 'ProcessorArchitecture="x64"'
check "the arm64 package says arm64" says "$TMP/arm64.xml" 'ProcessorArchitecture="arm64"'
for arch in x64 arm64; do
  check "$arch: the round's version" says "$TMP/$arch.xml" 'Version="1.0.1120.0"'
  check "$arch: the Store's identity" says "$TMP/$arch.xml" 'Name="MYOUN.Anicel"'
done
same_but_arch() {
  [ -s "$TMP/x64.xml" ] && diff -q \
    <(sed 's/ProcessorArchitecture="x64"/ARCH/' "$TMP/x64.xml") \
    <(sed 's/ProcessorArchitecture="arm64"/ARCH/' "$TMP/arm64.xml") >/dev/null
}
check "the two manifests differ in the architecture alone" same_but_arch
# A .anicel double-clicked in Explorer opens in Anicel (유저 2026-12-16,
# open-door-windows-open-with-Q3 「.anicel 만 연결 — 1.0.1 부터」): the
# package says so for that type alone, with a logo it holds at the sizes
# Explorer asks for.
for arch in x64 arm64; do
  check "$arch: a .anicel opens in the app" \
    says "$TMP/$arch.xml" '<uap:FileType>\.anicel</uap:FileType>'
done
one_type() {
  [ "$(grep -o '<uap:FileType>' "$TMP/x64.xml" | wc -l | tr -d ' ')" = 1 ]
}
check "and no other type does" one_type
logo_held() {
  local logo
  logo=$(sed -n 's|.*<uap:Logo>Assets\\\([A-Za-z0-9]*\)\.png</uap:Logo>.*|\1|p' \
    "$TMP/x64.xml")
  [ -n "$logo" ] && ( cd "$(dirname "$X64")" && "$TAR" -tf "$(basename "$X64")" ) \
    | grep -q "^Assets/$logo\.targetsize-"
}
check "the type's logo is in the package, at Explorer's sizes" logo_held
holds() { [ "$(inside "$1" Anicel.exe)" = "$2 stand-in" ]; }
check "the x64 package holds the x64 build" holds "$X64" x64
check "the arm64 package holds the arm64 build" holds "$ARM" arm64

pack 1120 arm; arm32_exit=$?
refused() { [ "$arm32_exit" = 1 ] && [ ! -e "$CO/build/windows/msix-arm" ]; }
check "an architecture it does not pack is refused" refused

echo "pass=$pass fail=$fail"
[ "$fail" -eq 0 ]
