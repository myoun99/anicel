#!/usr/bin/env bash
# PUTS THE APP ON THE IPAD OR IPHONE THIS MAC IS WIRED TO — a profile build,
# beside the app its user has from the store.
#
#   bash tool/to_device.sh [<device>]     the name or id devicectl lists;
#                                         none: the one that is wired
#
# 🚨NEVER THE STORE'S APP (관제 2026-12-28, card a-mac-comes-home-and-the-
# ipad-is-wired-to-it: 「사람이 기억할 규칙으로 두지 않는다」). A release build
# is com.myoun.anicel, and one put on by a cable goes over the app the user
# has, with their work in it. So this builds the profile one, which is
# com.myoun.anicel.qa (ios/Runner.xcodeproj), and reads the name off WHAT
# WAS BUILT before it is put anywhere: another name is refused, whatever
# made it so.
# ⚖️Profile and not debug: it runs as a release does, so what is measured is
# the app's — and a debug run on iOS 27 has hung as its debugger attached
# (flutter/flutter#196664).
#
# Exit 0 with the app started on the device; 1 when it was not; 2 for a
# question it cannot take.
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BESIDE=com.myoun.anicel.qa
APP="$HERE/build/ios/iphoneos/Runner.app"
[ "$(uname -s)" = Darwin ] || {
  echo "to_device: not a Mac" >&2
  exit 2
}
case "${1:-}" in
-*)
  echo "to_device: $1 — it takes a device and nothing else: what it puts there is a profile build" >&2
  exit 2
  ;;
esac

device="${1:-}"
if [ -z "$device" ]; then
  # The identifier of each one wired or paired and near, a line each.
  wired="$(xcrun devicectl list devices 2>/dev/null | grep -wE 'connected|available' \
    | grep -oE '[0-9A-Fa-f]{8}-[0-9A-Fa-f-]{16,27}')"
  case "$(printf '%s' "$wired" | grep -c .)" in
  1) device="$wired" ;;
  0)
    echo "to_device: 이어진 기기가 없다 — 선으로 잇고, 기기에서 「신뢰」 와 개발자 모드를 켠다" >&2
    exit 1
    ;;
  *)
    echo "to_device: 이어진 기기가 여럿이다 — 하나를 고른다:" >&2
    printf '%s\n' "$wired" >&2
    exit 2
    ;;
  esac
fi

( cd "$HERE" && flutter build ios --profile ) || exit 1

built="$(plutil -extract CFBundleIdentifier raw "$APP/Info.plist" 2>/dev/null)"
if [ "$built" != "$BESIDE" ]; then
  echo "to_device: ⛔지은 앱의 이름이 ${built:-없음} 이다 — $BESIDE 가 아니면 넣지 않는다(유저의 앱을 덮는다)" >&2
  exit 1
fi
xcrun devicectl device install app --device "$device" "$APP" || exit 1
xcrun devicectl device process launch --terminate-existing --device "$device" "$BESIDE"
