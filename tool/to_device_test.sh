#!/usr/bin/env bash
# What tool/to_device.sh puts on a device, and what it refuses to — over
# stand-ins for the Mac's programs, on any machine. Run by hand (`bash
# tool/to_device_test.sh [<another to_device.sh>]`); the suite spawns no
# process.
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="${1:-$HERE/tool/to_device.sh}"
E="$(mktemp -d)"
trap 'rm -rf "$E"' EXIT
FAILS=0
CALLS="$E/calls"
ONE=11111111-2222-3333-4444-555555555555
TWO=66666666-7777-8888-9999-AAAAAAAAAAAA

is() {
  if [ "$2" = "$3" ]; then printf '  ok   %s\n' "$1"
  else printf '  FAIL %s — got [%s], want [%s]\n' "$1" "$2" "$3"; FAILS=$((FAILS + 1)); fi
}
stand() {
  printf '#!/usr/bin/env bash\necho "%s $*" >> "%s"\n%s\n' "$1" "$CALLS" "$2" > "$E/bin/$1"
  chmod +x "$E/bin/$1"
}
# A Mac wired to what $1 lists, whose build comes out named $2.
mac() {
  rm -rf "$E/bin" "$E/clone"
  mkdir -p "$E/bin" "$E/clone/tool"
  : > "$CALLS"
  cp "$SCRIPT" "$E/clone/tool/to_device.sh"
  printf '%s\n' "$1" > "$E/list"
  stand uname 'echo Darwin'
  stand flutter ''
  stand plutil "echo $2"
  stand xcrun "case \"\$*\" in *'list devices'*) cat '$E/list' ;; esac"
}
put() { PATH="$E/bin:$PATH" bash "$E/clone/tool/to_device.sh" "$@" >"$E/out" 2>&1; RC=$?; }
calls() { grep -E "$1" "$CALLS" | tr '\n' ';'; }

echo "== one device wired"
mac "iPad   $ONE   connected   iPad Pro
old    $TWO   unavailable iPhone" com.myoun.anicel.qa
put
is "ends well" "$RC" 0
is "built it as a profile build" "$(calls '^flutter')" "flutter build ios --profile;"
is "put it there and started it" "$(calls 'install|launch')" \
  "xcrun devicectl device install app --device $ONE $E/clone/build/ios/iphoneos/Runner.app;xcrun devicectl device process launch --terminate-existing --device $ONE com.myoun.anicel.qa;"

echo "== a build that came out as the store's app"
mac "iPad $ONE connected" com.myoun.anicel
put
is "is refused" "$RC" 1
is "and nothing is put anywhere" "$(calls 'install|launch')" ""
mac "iPad $ONE connected" ""
put
is "as is one with no name" "$RC $(calls 'install|launch')" "1 "

echo "== a build that failed"
mac "iPad $ONE connected" com.myoun.anicel.qa
stand flutter 'exit 1'
put
is "puts nothing, though an older one is there" "$RC $(calls 'install|launch')" "1 "

echo "== asked for a release"
mac "iPad $ONE connected" com.myoun.anicel.qa
put --release
is "is refused before anything is built" "$RC $(calls 'flutter|install')" "2 "

echo "== which device"
mac "iPad $TWO unavailable" com.myoun.anicel.qa
put
is "none near: nothing is built" "$RC $(calls 'flutter|install')" "1 "
mac "iPad $ONE connected
iPhone $TWO available (paired)" com.myoun.anicel.qa
put
is "two: it asks which" "$RC $(calls 'flutter|install')" "2 "
put "$TWO"
is "and takes the one named" "$RC $(calls 'device install' | grep -c -- "--device $TWO")" "0 1"

echo
echo "== $FAILS failed"
exit "$FAILS"
