#!/usr/bin/env bash
# Local/CI test suite for verify.sh against tests/mock_server.py.
# Note: the ::add-mask:: line is consumed by the Actions runner and never shown,
# so the leak check ignores it.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
PORT="${PORT:-18765}"
python3 tests/mock_server.py "$PORT" 3 & srv=$!
trap 'kill $srv 2>/dev/null' EXIT
for _ in $(seq 1 50); do curl -fsS "http://127.0.0.1:$PORT/version" >/dev/null 2>&1 && break; sleep 0.1; done

pass=0; fail=0
check() { # check <name> <expect: ok|fail> <grep-in-output> -- env...
  local name=$1 want=$2 needle=$3; shift 4
  local out rc out_file; out_file=$(mktemp)
  out=$(env GITHUB_OUTPUT="$out_file" INPUT_URL="http://127.0.0.1:$PORT" INPUT_INTERVAL=1 "$@" ./verify.sh 2>&1); rc=$?
  out+=$'\n'"$(cat "$out_file")"; rm -f "$out_file"
  if { [ "$want" = ok ] && [ $rc -eq 0 ]; } || { [ "$want" = fail ] && [ $rc -ne 0 ]; }; then
    if grep -qF -- "$needle" <<<"$out"; then pass=$((pass+1)); echo "PASS $name"; return; fi
  fi
  fail=$((fail+1)); echo "FAIL $name (rc=$rc)"; while IFS= read -r line; do echo "    $line"; done <<<"$out"
}

HOOK="http://127.0.0.1:$PORT/deploy?key=s3cr3t"
check "deploy image then wait for new version" ok "version=abc1234" -- \
  INPUT_DEPLOY_HOOK="$HOOK" INPUT_IMAGE="ghcr.io/me/app:abc1234" INPUT_EXPECTED_VERSION=abc1234 INPUT_TIMEOUT=30
check "image is URL-encoded and appended with &" ok "imgURL=ghcr.io%2Fme%2Fapp%3Aabc1234" -- \
  bash -c "curl -fsS http://127.0.0.1:$PORT/last-deploy; echo"
check "hook secret never printed" ok "Deploy hook accepted" -- \
  INPUT_DEPLOY_HOOK="$HOOK" INPUT_IMAGE="ghcr.io/me/app:def5678" INPUT_EXPECTED_VERSION=def5678 INPUT_TIMEOUT=30
if out=$(env INPUT_URL="http://127.0.0.1:$PORT" INPUT_INTERVAL=1 INPUT_DEPLOY_HOOK="$HOOK" INPUT_IMAGE=x:y INPUT_EXPECTED_VERSION=y ./verify.sh 2>&1) && grep -v '^::add-mask::' <<<"$out" | grep -q s3cr3t; then
  fail=$((fail+1)); echo "FAIL hook leaked into output"; else pass=$((pass+1)); echo "PASS hook not in output"; fi
check "verify only, plain text body" ok "version=y" -- \
  INPUT_VERSION_PATH=/plain INPUT_VERSION_FIELD= INPUT_EXPECTED_VERSION=y INPUT_TIMEOUT=10
check "nested JSON field" ok "version=y" -- \
  INPUT_VERSION_FIELD=build.commit INPUT_EXPECTED_VERSION=y INPUT_TIMEOUT=10
check "consecutive matches required" ok "version=y" -- \
  INPUT_EXPECTED_VERSION=y INPUT_CONSECUTIVE=3 INPUT_TIMEOUT=15
check "times out with last seen version" fail "last saw 'y'" -- \
  INPUT_EXPECTED_VERSION=never INPUT_TIMEOUT=3
check "unreachable service times out" fail "last saw '(unreachable)'" -- \
  INPUT_URL="http://127.0.0.1:1" INPUT_EXPECTED_VERSION=x INPUT_TIMEOUT=2
check "hook HTTP error fails fast" fail "deploy hook returned HTTP 500" -- \
  INPUT_DEPLOY_HOOK="http://127.0.0.1:$PORT/deploy-fail" INPUT_EXPECTED_VERSION=x INPUT_TIMEOUT=5
check "image without hook rejected" fail "deploy-hook is empty" -- \
  INPUT_IMAGE=x:y INPUT_EXPECTED_VERSION=y
check "bad timeout rejected" fail "timeout must be a positive integer" -- \
  INPUT_EXPECTED_VERSION=y INPUT_TIMEOUT=abc
check "bad url rejected" fail "url must start with http" -- \
  INPUT_URL="ftp://x" INPUT_EXPECTED_VERSION=y

echo "passed=$pass failed=$fail"
[ "$fail" -eq 0 ]
