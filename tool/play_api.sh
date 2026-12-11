# The Google Play Developer API as the round's service account reaches it,
# sourced by tool/play_upload.sh and tool/play_universal_apk.sh.
#
# Split out of play_upload.sh when the second caller came (관제 2026-12-11,
# the site's APK from Play): the token is one algorithm, and two copies of
# a signing step drift apart.

die() {
  echo "::error::$*" >&2
  exit 1
}

package=com.myoun.anicel
api_root=${PLAY_API_ROOT:-https://androidpublisher.googleapis.com}
token_url=${PLAY_TOKEN_URL:-https://oauth2.googleapis.com/token}

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# Google writes the key one field a line.
field() {
  tr -d '\r' < "$1" | sed -n "s/^ *\"$2\": *\"\(.*\)\",\{0,1\}\$/\1/p"
}

value() {
  sed -n "s/.*\"$1\" *: *\"\([^\"]*\)\".*/\1/p" | head -n 1
}

b64url() {
  openssl base64 -A | tr '+/' '-_' | tr -d '='
}

# An access token for the key's service account, on stdout.
play_token() {
  local key=$1 email now header claim signature token
  email=$(field "$key" client_email)
  [ -n "$email" ] || die "no client_email in the key"
  printf '%b' "$(field "$key" private_key)" > "$work/key.pem"

  now=$(date +%s)
  header=$(printf '{"alg":"RS256","typ":"JWT"}' | b64url)
  claim=$(printf '{"iss":"%s","scope":"%s","aud":"%s","iat":%d,"exp":%d}' \
    "$email" \
    'https://www.googleapis.com/auth/androidpublisher' \
    'https://oauth2.googleapis.com/token' \
    "$now" "$((now + 3600))" | b64url)
  signature=$(printf '%s.%s' "$header" "$claim" |
    openssl dgst -sha256 -sign "$work/key.pem" -binary | b64url)
  rm -f "$work/key.pem"
  [ -n "$signature" ] || die "the key would not sign"

  token=$(curl -sS --max-time 60 "$token_url" \
    --data-urlencode 'grant_type=urn:ietf:params:oauth:grant-type:jwt-bearer' \
    --data-urlencode "assertion=$header.$claim.$signature" | value access_token)
  [ -n "$token" ] || die "Google gave no token"
  printf '%s' "$token"
}

# The response, or Play's own words and a failure. Needs $token.
call() {
  local what=$1 body
  shift
  body=$(curl -sS --fail-with-body --max-time 1800 \
    -H "authorization: Bearer $token" "$@" 2>&1) || die "$what: $body"
  printf '%s' "$body"
}
