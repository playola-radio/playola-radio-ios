#!/usr/bin/env bash
# Stand-in for the server's tape renderer in the demo environment (see factory/DEMO.md).
#
# The real renderer is an AWS Lambda the demo has no credentials for, so no tape ever completes
# there. This gives the demo user one completed tape: a row in the demo database, plus a sample
# video and poster in the backend's local S3 stand-in. It only ever touches the disposable demo.
# Safe to re-run: each run replaces the previous demo tape. Run it again after the demo backend
# restarts, because the S3 stand-in keeps its files in memory.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PLAYOLA_SERVER_DIR="${PLAYOLA_SERVER_DIR:-$HOME/playola/playola}"
COMPOSE_ENV="$PLAYOLA_SERVER_DIR/docker/demo/compose.env"
FIXTURES="$ROOT/scripts/fixtures/tapes"
# Marks the row as ours, so a re-run deletes only the tape an earlier run made.
DEMO_RENDER_VERSION="ios-demo-tape"

fail() {
  echo "demo-tape: $*" >&2
  exit 1
}

[ -f "$COMPOSE_ENV" ] ||
  fail "$COMPOSE_ENV not found. Set PLAYOLA_SERVER_DIR to an up-to-date checkout of playola-radio/playola."

compose_value() {
  sed -n "s/^$1=//p" "$COMPOSE_ENV"
}

TAPES_BUCKET="$(compose_value TAPES_BUCKET)"
[ -n "$TAPES_BUCKET" ] ||
  fail "TAPES_BUCKET is missing from $COMPOSE_ENV; update that server checkout (the demo needs its tapes bucket)."
DEMO_DATABASE="$(compose_value DEMO_DATABASE)"
DEMO_API_PORT="$(compose_value SERVER_PORT)"
S3_STANDIN_PORT="$(compose_value S3_STANDIN_PORT)"
DEMO_API_URL="http://localhost:${DEMO_API_PORT:-10070}"
S3_STANDIN_URL="http://127.0.0.1:${S3_STANDIN_PORT:-10090}"

api_get() {
  curl -fsS -m 30 -H "Authorization: Bearer $TOKEN" "$DEMO_API_URL$1" ||
    fail "GET $DEMO_API_URL$1 failed"
}

demo_sql() {
  (cd "$PLAYOLA_SERVER_DIR" && docker compose --env-file docker/demo/compose.env exec -T postgres \
    psql --username=postgres --dbname="${DEMO_DATABASE:-playola_demo}" -v ON_ERROR_STOP=1 -q) ||
    fail "could not write to the demo database"
}

upload() {
  curl -fsS -m 30 -o /dev/null -X PUT -H "Content-Type: $3" --data-binary "@$1" "$S3_STANDIN_URL/$2" ||
    fail "could not upload to the S3 stand-in at $S3_STANDIN_URL"
}

upload_quietly() {
  curl -fs -m 5 -o /dev/null -X PUT -H "Content-Type: image/jpeg" \
    --data-binary "@$FIXTURES/tape-sample.jpg" "$S3_STANDIN_URL/$1"
}

range_status() {
  curl -s -m 5 -o /dev/null -w '%{http_code}' -r 0-1 "$S3_STANDIN_URL/$1" || true
}

# iOS only streams video from a server that answers byte ranges, as real S3 does. A stand-in that
# doesn't is restarted once with scripts/demo-s3-range.mjs loaded; one that does is left alone.
ensure_byte_ranges() {
  local probe="$TAPES_BUCKET/range-probe" patch
  upload "$FIXTURES/tape-sample.jpg" "$probe" image/jpeg
  [ "$(range_status "$probe")" != 206 ] || return 0
  echo "Restarting the demo's S3 stand-in with byte-range support"
  patch="data:text/javascript;base64,$(base64 <"$ROOT/scripts/demo-s3-range.mjs" | tr -d '\n')"
  (cd "$PLAYOLA_SERVER_DIR" && docker compose --env-file docker/demo/compose.env \
    -f docker-compose.yml -f docker-compose.demo.yml -f - up -d --no-deps s3-standin) <<YAML ||
services:
  s3-standin:
    command: ["node", "--experimental-strip-types", "--import", "$patch", "/standin/server.mts"]
YAML
    fail "could not restart the S3 stand-in"
  local tries=0
  until upload_quietly "$probe"; do
    tries=$((tries + 1))
    [ "$tries" -lt 30 ] || fail "the S3 stand-in did not come back at $S3_STANDIN_URL"
    sleep 1
  done
  [ "$(range_status "$probe")" = 206 ] || fail "the S3 stand-in still ignores byte ranges, so iOS can't play its videos"
}

# Only a development server answers dev-login, so this is also the proof that we are on the demo.
LOGIN="$(curl -fsS -m 30 -X POST "$DEMO_API_URL/v1/auth/dev-login")" ||
  fail "POST $DEMO_API_URL/v1/auth/dev-login failed; is the demo backend up? (make demo-env)"
TOKEN="$(python3 -c 'import json,sys; print(json.load(sys.stdin)["playolaToken"])' <<<"$LOGIN")"
USER_ID="$(api_get /v1/users/me | python3 -c 'import json,sys; print(json.load(sys.stdin)["id"])')"

# The sample video is Reckless Kelly's, so use their station; otherwise any station with an artist.
STATION_ID="$(api_get /v1/station-lists | python3 -c '
import json, sys
stations = [item["station"] for station_list in json.load(sys.stdin)
            for item in station_list.get("items") or [] if item.get("station")]
stations = [station for station in stations if station.get("curatorName")]
stations.sort(key=lambda station: station["curatorName"] != "Reckless Kelly")
print(stations[0]["id"] if stations else "")
')"
[ -n "$STATION_ID" ] || fail "GET /v1/station-lists has no station with a curator name"

TAPE_ID="$(uuidgen | tr '[:upper:]' '[:lower:]')"
SHARE_SLUG="$(python3 -c 'import secrets,string; print("".join(secrets.choice(string.ascii_letters + string.digits) for _ in range(8)))')"

ensure_byte_ranges
upload "$FIXTURES/tape-sample.mp4" "$TAPES_BUCKET/tapes/$STATION_ID/$TAPE_ID.mp4" video/mp4
upload "$FIXTURES/tape-sample.jpg" "$TAPES_BUCKET/tapes/$STATION_ID/$TAPE_ID.jpg" image/jpeg

demo_sql <<SQL
BEGIN;
DELETE FROM tapes WHERE "listenerId" = '$USER_ID' AND "renderVersion" = '$DEMO_RENDER_VERSION';
INSERT INTO tapes (id, "listenerId", "stationId", type, status, "recordedAt", "durationMS",
                   "shareSlug", "renderVersion", "seenAt")
VALUES ('$TAPE_ID', '$USER_ID', '$STATION_ID', 'qa', 'completed', now(), 10000,
        '$SHARE_SLUG', '$DEMO_RENDER_VERSION', NULL);
COMMIT;
SQL

URLS="$(api_get /v1/tapes | python3 -c '
import json, sys
tape = next((t for t in json.load(sys.stdin) if t["id"] == sys.argv[1]), None)
if tape is None:
    sys.exit("demo-tape: GET /v1/tapes does not list the demo tape")
missing = [key for key in ("videoUrl", "posterUrl", "shareUrl") if not tape.get(key)]
if missing:
    sys.exit("demo-tape: GET /v1/tapes returned no " + ", ".join(missing)
             + "; the server checkout is too old for the Your Tapes screens")
print(tape["videoUrl"], tape["posterUrl"], tape["shareUrl"], sep="\n")
' "$TAPE_ID")"
while IFS= read -r url; do
  curl -fsS -m 30 -o /dev/null "$url" ||
    fail "$url does not answer; the demo server must serve tapes from its S3 stand-in"
done <<<"$URLS"

echo "Demo tape ready: Your Library > Your Tapes ($(tail -n 1 <<<"$URLS"))"
