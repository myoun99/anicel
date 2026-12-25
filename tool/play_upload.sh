#!/usr/bin/env bash
# Publishes a release bundle on Google Play's closed test, through the Google
# Play Developer API and a service account.
#
#   bash tool/play_upload.sh <bundle.aab> <build number> <key.json>
#   bash tool/play_upload.sh <bundle.aab> <build number> <key.json> --check
#
# --check does all of it but publish: the bundle goes into an edit, Play
# validates the edit, and the edit is thrown away.
#
# play-auto-upload (유저 2026-10-31 「지금 빌드시 자동으로 올리는것도
# 할수있나? 플레이스토어쪽?」). The control tower's round calls this once a
# build has shipped. ⛔The key lives in the user's `app key` folder, so its
# path is an argument. ⛔A testing track only: production is the user's own
# call (「릴리즈 할때도 같은방식으로」 is a command of its own, not the round),
# and the account holds no right to it.
#
# What's new goes with the bundle, in the languages the listing has
# (tool/store_notes.dart, tool/play_release.dart; card play-shows-no-whats-
# new). A version whose big things are not chosen yet goes out without: a
# test build is made every day, and the choosing waits for the version.

set -uo pipefail

. "$(dirname "$0")/play_api.sh"

bundle=${1:-}
number=${2:-}
key=${3:-}
mode=${4:-publish}

[ -f "$bundle" ] || die "no bundle at '$bundle'"
case "$number" in
  ''|*[!0-9]*) die "build number must be digits, got '$number'" ;;
esac
[ -f "$key" ] || die "no key at '$key'"
case "$mode" in
  publish|--check) ;;
  *) die "unknown option '$mode'" ;;
esac

# The API's name for the closed test: 1084 stood there, read 2026-10-31.
track=alpha
tree="$(cd "$(dirname "$0")/.." && pwd)"
version=$(tr -d '\r' < "$tree/pubspec.yaml" |
  sed -n 's/^version: *\([^+]*\).*/\1/p')

# Before anything is asked of Play: notes that do not hold send nothing.
notes=()
( cd "$tree" && dart tool/store_notes.dart "$work/notes" "$number" )
case $? in
  0) notes=("$work/notes/google-play") ;;
  66) echo "play: nothing of $version is chosen for the stores yet — it goes without notes" ;;
  *) die "the notes of $version were not made" ;;
esac

token=$(play_token "$key") || exit 1

app="$api_root/androidpublisher/v3/applications/$package"

edit=$(call 'opening an edit' -X POST -H 'content-type: application/json' \
  -d '{}' "$app/edits" | value id) || exit 1
[ -n "$edit" ] || die "Play opened no edit"

call 'uploading the bundle' -X POST -T "$bundle" -H 'expect:' \
  -H 'content-type: application/octet-stream' \
  "$api_root/upload/androidpublisher/v3/applications/$package/edits/$edit/bundles?uploadType=media" \
  > /dev/null

call 'reading the listing' "$app/edits/$edit/listings" \
  > "$work/listings.json"
dart "$tree/tool/play_release.dart" "$work/listings.json" "$work/release.json" \
  "$track" "$number" "$version" ${notes[@]+"${notes[@]}"} \
  || die "the release was not written"
call 'naming the release' -X PUT -H 'content-type: application/json' \
  --data-binary "@$work/release.json" \
  "$app/edits/$edit/tracks/$track" > /dev/null

call 'validating the edit' -X POST -d '' "$app/edits/$edit:validate" \
  > /dev/null

if [ "$mode" = --check ]; then
  call 'throwing the edit away' -X DELETE "$app/edits/$edit" > /dev/null
  echo "play: $number ($version) validates for the closed test; nothing published"
  exit 0
fi

call 'publishing' -X POST -d '' "$app/edits/$edit:commit" > /dev/null
echo "play: $number ($version) sent to the closed test"
