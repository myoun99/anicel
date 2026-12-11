#!/usr/bin/env bash
# Fetches the universal APK Google Play made from a build's bundle, signed
# with Play's app signing key, through the Google Play Developer API and a
# service account.
#
#   bash tool/play_universal_apk.sh <build number> <key.json> <out.apk>
#
# Its last line is `certificate=<SHA-256>`, the signing certificate as Play
# names it, for the caller to hold the file against.
#
# 🗣️store-distribution-plan-Q8 (Play 키 하나로) · 유저 2026-12-11 「사이트에
# apk랑 플레이스토어 테스터등록 이렇게 두개 마련하는방식」: the site's APK is
# the one Play signs, so it and a Play install update each other. The control
# tower's round calls this once tool/play_upload.sh has sent the bundle.
# It only reads: no edit is opened, nothing on Play changes.

set -uo pipefail

. "$(dirname "$0")/play_api.sh"

number=${1:-}
key=${2:-}
out=${3:-}

case "$number" in
  ''|*[!0-9]*) die "build number must be digits, got '$number'" ;;
esac
[ -f "$key" ] || die "no key at '$key'"
[ -n "$out" ] || die "no file to write the APK to"

token=$(play_token "$key") || exit 1

app="$api_root/androidpublisher/v3/applications/$package"

# Play makes the APKs from a bundle some time after it arrives; until then
# the list names no universal APK. Asked once a minute, for half an hour.
list=""
for _ in $(seq 30); do
  list=$(call 'listing the APKs Play made' "$app/generatedApks/$number") || exit 1
  [ "$(printf '%s' "$list" | grep -c '"generatedUniversalApk"')" -gt 0 ] && break
  sleep 60
done
universal=$(printf '%s' "$list" | grep -c '"generatedUniversalApk"')
# One per signing key: a second key would make "the" APK a choice.
[ "$universal" = 1 ] || die "Play lists $universal universal APK(s) for $number, not 1"
id=$(printf '%s' "$list" | grep -A1 '"generatedUniversalApk"' | value downloadId)
certificate=$(printf '%s' "$list" | value certificateSha256Hash)
[ -n "$id" ] || die "Play named no download for the universal APK"
[ -n "$certificate" ] || die "Play named no signing certificate"

# The id is base64: its + / = are spelled out in a path.
path_id=$(printf '%s' "$id" | sed 's/+/%2B/g; s|/|%2F|g; s/=/%3D/g')
curl -sS --fail-with-body --max-time 1800 -L -o "$out.part" \
  -H "authorization: Bearer $token" \
  "$app/generatedApks/$number/downloads/$path_id:download?alt=media" \
  || die "downloading the universal APK: $(head -c 2000 "$out.part" 2>/dev/null)"
mv -f "$out.part" "$out"

echo "play: $number's universal APK, $(wc -c < "$out") bytes"
echo "certificate=$certificate"
