#!/usr/bin/env bash
# Submits a promoted build's Store packages to Microsoft's certification,
# published once they pass it — through the Microsoft Store submission API
# and an Entra ID app that Partner Center names.
#
#   bash tool/ms_store_submit.sh <key.json> <notes> <package.msix>…
#   bash tool/ms_store_submit.sh <key.json> <notes> <package.msix>… --check
#
# <key.json>: {"tenantId", "clientId", "clientSecret"} of the Entra ID app
# the user linked to Partner Center (Account settings › User management ›
# Azure AD applications, Manager). ⛔It lives in the user's `app key`
# folder, so its path is an argument (as tool/play_upload.sh's key's), and
# nothing here prints it.
# <notes>: tool/store_notes.dart's `microsoft/` folder.
# --check makes the submission and sends its changes, then deletes it:
# nothing is uploaded or committed.
#
# 🗣️유저 2026-12-14 (release-train-after-launch-Q7 = submit): the round
# submits the review (card the-round-submits-to-the-stores-itself).
# 🗣️유저 2026-12-20: what passes is published, no button after it — the
# submission is made `Immediate` (tool/ms_store_submission.dart). ⛔So the
# commit below is a release: only the round runs this without --check,
# after the user's 「게시」.
# ⚠️A SUBMISSION ALREADY PENDING IN PARTNER CENTER STOPS THIS: it is the
# user's draft, or a round's that did not end — which one is not this
# script's to guess, and the API allows one at a time.
set -uo pipefail
die() { echo "ms_store_submit: $*" >&2; exit 1; }
HERE="$(cd "$(dirname "$0")" && pwd)"
# The app's Store ID (Fastfile and the site's badge: apps.microsoft.com/detail/…).
APP=9N23RV5H7F6S
API="https://manage.devcenter.microsoft.com/v1.0/my/applications/$APP"

key=${1:-}
notes=${2:-}
shift 2 2>/dev/null || die "usage: ms_store_submit.sh <key.json> <notes> <package.msix>… [--check]"
mode=publish
packages=()
for a in "$@"; do
  case "$a" in
    --check) mode=check ;;
    *.msix) [ -f "$a" ] || die "no package at '$a'"; packages+=("$a") ;;
    *) die "not a package: '$a'" ;;
  esac
done
[ -f "$key" ] || die "no key at '$key'"
[ -d "$notes" ] || die "no notes at '$notes'"
[ ${#packages[@]} -gt 0 ] || die "no package named"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/ms-store.XXXXXX")" || exit 2
trap 'rm -rf "$TMP"' EXIT

field() { # file, dotted path — one field of a JSON file
  node -e 'let v = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
    for (const k of process.argv[2].split(".")) v = v == null ? v : v[k];
    process.stdout.write(v == null ? "" : String(v));' "$1" "$2"
}

# The token: client credentials, for the Store's resource.
tenant=$(field "$key" tenantId)
client=$(field "$key" clientId)
secret=$(field "$key" clientSecret)
[ -n "$tenant" ] && [ -n "$client" ] && [ -n "$secret" ] \
  || die "the key needs tenantId, clientId and clientSecret"
curl -sS -X POST "https://login.microsoftonline.com/$tenant/oauth2/token" \
  --data-urlencode grant_type=client_credentials \
  --data-urlencode "client_id=$client" \
  --data-urlencode "client_secret=$secret" \
  --data-urlencode resource=https://manage.devcenter.microsoft.com \
  -o "$TMP/token.json" || die "the token was not given"
token=$(field "$TMP/token.json" access_token)
[ -n "$token" ] || die "the token was not given: $(field "$TMP/token.json" error_description | head -c 300)"
# ⚠️A POST WITH NOTHING TO SAY STILL SAYS SO: curl sends no length for a POST
# it was given no body for, and the Store's front answers 411 「Length
# Required」 before the API hears it (2026-12-23, 1.0.1 — the first
# submission asked for real; making one and committing one are both such).
store() { # method, url, [body file] — the answer in $TMP/answer.json, the HTTP code out
  local body=()
  if [ -n "${3:-}" ]; then
    body=(-H 'Content-Type: application/json' --data-binary "@$3")
  elif [ "$1" = POST ]; then
    body=(-H 'Content-Length: 0')
  fi
  curl -sS -X "$1" -H "Authorization: Bearer $token" "${body[@]}" \
    -o "$TMP/answer.json" -w '%{http_code}' "$2"
}

code=$(store GET "$API")
[ "$code" = 200 ] || die "the app did not answer ($code): $(head -c 300 "$TMP/answer.json")"
pending=$(field "$TMP/answer.json" pendingApplicationSubmission.id)
[ -z "$pending" ] || die "submission $pending is already pending in Partner Center — finish or delete it there first"

code=$(store POST "$API/submissions")
[ "$code" = 201 ] || [ "$code" = 200 ] || die "no submission was made ($code): $(head -c 300 "$TMP/answer.json")"
cp "$TMP/answer.json" "$TMP/cloned.json"
id=$(field "$TMP/cloned.json" id)
upload=$(field "$TMP/cloned.json" fileUploadUrl)
[ -n "$id" ] && [ -n "$upload" ] || die "the submission came without an id or an upload address"
echo "submission $id made"
gone() { store DELETE "$API/submissions/$id" > /dev/null; }

dart "$HERE/ms_store_submission.dart" "$TMP/cloned.json" "$TMP/next.json" \
  "$notes" "${packages[@]}" || { gone; die "the submission's changes were not made"; }
code=$(store PUT "$API/submissions/$id" "$TMP/next.json")
[ "$code" = 200 ] || { gone; die "the submission's changes were refused ($code): $(head -c 500 "$TMP/answer.json")"; }

if [ "$mode" = check ]; then
  gone
  echo "check: submission $id took the changes, and was deleted"
  exit 0
fi

# The packages go up in one zip, at the address the submission gave —
# zipped by Windows' own tar (bsdtar: `-a` makes a .zip of the name; Git's
# GNU tar makes none), as release_round.sh zips the Windows build.
cp "${packages[@]}" "$TMP/" || { gone; die "the packages could not be copied"; }
names=()
for p in "${packages[@]}"; do names+=("$(basename "$p")"); done
( cd "$TMP" && "${WINTAR:-/c/Windows/System32/tar.exe}" -a -cf packages.zip "${names[@]}" ) \
  || { gone; die "zipping the packages failed"; }
code=$(curl -sS -X PUT -H 'x-ms-blob-type: BlockBlob' --data-binary "@$TMP/packages.zip" \
  -o /dev/null -w '%{http_code}' "$upload")
[ "$code" = 201 ] || { gone; die "the packages did not go up ($code)"; }

code=$(store POST "$API/submissions/$id/commit")
[ "$code" = 202 ] || [ "$code" = 200 ] || die "submission $id was not committed ($code): $(head -c 300 "$TMP/answer.json")"
# Committed: it is Partner Center's now, and its first steps are read.
for _ in $(seq 1 60); do
  sleep 20
  store GET "$API/submissions/$id/status" > /dev/null
  status=$(field "$TMP/answer.json" status)
  case "$status" in
    CommitStarted) continue ;;
    CommitFailed) die "submission $id failed its commit: $(head -c 800 "$TMP/answer.json")" ;;
    *) echo "submission $id: $status — certification follows, and it is published once it passes"; exit 0 ;;
  esac
done
die "submission $id was still committing after twenty minutes — see Partner Center"
