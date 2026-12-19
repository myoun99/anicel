# WHETHER A FOLDER'S PACKAGES WANT RESOLVING AGAIN — sourced by tool/lane.sh
# (the trunk's app, trunk_resolved) and tool/resolve_packages.sh (`--moved`:
# the trunk's packages the app does not depend on).
#
# The rule is flutter's, asked before `flutter run` or `flutter analyze`
# resolves for itself: a pubspec or a lock newer than its resolution.
# 🗣️관제 2026-12-18 (card a-landing-that-changes-the-lock-leaves-the-main-
# checkout-unresolved, 🤖검증 실패 2026-12-17 11:04): on its own it stays
# true for good. `pub get` writes nothing when nothing changed, so a merge
# that moved the pubspec and not what it resolves to (2026-12-13 19:26 — the
# trunk's package_config.json was still the one of 12-04) had every land
# after it run `flutter pub get --offline` in the trunk: the user's studio
# checkout, where their own builds run. So a resolve here that succeeded
# leaves a stamp, and the resolution a pubspec is weighed against is the
# later of the two. With no package list the stamp counts for nothing, and
# the folder wants one when it has a pubspec or a lock at all, as before
# (`-nt` of a file that is not there: true when the first one is) — ⚠️not
# 「always」: lane_test.sh's trunk has neither until section V, and an empty
# list written there broke its next `dart` build (section T).
# Its example/ counts as its own: one `pub get` resolves both
# (tool/resolve_packages.sh).

PUB_STAMP=.dart_tool/lane-pub-resolved

pub_moved() {
  local since="$1/.dart_tool/package_config.json" file
  [ -e "$since" ] && [ "$1/$PUB_STAMP" -nt "$since" ] && since="$1/$PUB_STAMP"
  for file in pubspec.yaml pubspec.lock example/pubspec.yaml \
    example/pubspec.lock; do
    [ "$1/$file" -nt "$since" ] && return 0
  done
  return 1
}

pub_resolved() {
  mkdir -p "$1/.dart_tool" && touch "$1/$PUB_STAMP"
}
