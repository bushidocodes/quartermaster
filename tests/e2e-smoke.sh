#!/usr/bin/env bash
# End-to-end smoke test: drives the running web app over HTTP with curl.
# Covers the login gate, login/logout, session persistence across pages, and
# an add/list/delete round trip. Needs the stack up (docker compose up) and the
# demo data from sql/isd.sql (user x11111, password abc).
#
# Usage: tests/e2e-smoke.sh [base-url]      (default http://localhost:8080)
set -u
BASE=${1:-http://localhost:8080}
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
JAR=$TMP/jar
SERIAL=E2E$(date +%s | tail -c 6)
fail=0

# req NAME EXPECTED_STATUS BODY_OR_HEADER_REGEX METHOD PATH [curl args...]
req() {
	local name=$1 want=$2 pat=$3 method=$4 path=$5; shift 5
	local got
	got=$(curl -s -o "$TMP/$name.body" -D "$TMP/$name.hdr" -w '%{http_code}' \
		-b "$JAR" -c "$JAR" -X "$method" "$BASE$path" "$@")
	local ok=1
	[ "$got" = "$want" ] || ok=0
	if [ -n "$pat" ] && ! grep -qiE "$pat" "$TMP/$name.body" "$TMP/$name.hdr"; then ok=0; fi
	# A PHP warning/notice/fatal in any page is a failure.
	if grep -qE '(Warning|Notice|Deprecated|Fatal error|Parse error):' "$TMP/$name.body"; then ok=0; fi
	if [ $ok = 1 ]; then echo "PASS $name ($got)"; else echo "FAIL $name (got $got, wanted $want /$pat/)"; fail=1; fi
}

req gate_redirects_anonymous  302 'Location: /app/login.php' GET /app/
req login_page                200 'Log In'                    GET /app/login.php
req bad_password_rejected     200 'Invalid user ID or password' POST /app/login.php -d userID=x11111 -d password=wrong
req login                     302 'Location: /app/'           POST /app/login.php -d userID=x11111 -d password=abc
req home_when_logged_in       200 'Equipment'                 GET /app/
req equipment_list            200 '<table'                    GET /app/equipment/
req people_list               200 '<table'                    GET /app/people/
req reservations_list         200 'eservation'                GET /app/reservations/
req equipment_add             302 "added=$SERIAL"             POST /app/equipment/add.php \
	-d serialNumber="$SERIAL" -d availability=1 -d dateAdded=2026-01-01 -d workingStatus=ok -d role=laptop -d image=Base
req equipment_listed          200 "$SERIAL"                   GET /app/equipment/
req equipment_delete          302 'Deleted'                   POST /app/equipment/delete.php -d serialNumber="$SERIAL"
req logout                    302 'Location: /app/login.php'  GET /app/logout.php
req gate_after_logout         302 'Location: /app/login.php'  GET /app/
req mutation_blocked_logged_out 302 'Location: /app/login.php' POST /app/equipment/add.php -d serialNumber=NOPE -d role=laptop

[ $fail = 0 ] && echo "e2e smoke: all passed" || echo "e2e smoke: FAILED"
exit $fail
