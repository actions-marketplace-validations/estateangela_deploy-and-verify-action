#!/usr/bin/env bash
# Deploy (optional) and wait until the service reports the expected version.
# Reads INPUT_* environment variables; see action.yml. Runs outside Actions too.
set -euo pipefail

OUT="${GITHUB_OUTPUT:-/dev/null}"
SUMMARY="${GITHUB_STEP_SUMMARY:-/dev/null}"
log() { printf '%s\n' "$*"; }
err() { printf '::error::%s\n' "$*"; exit 1; }
int() { [[ "$2" =~ ^[0-9]+$ ]] && [ "$2" -gt 0 ] || err "$1 must be a positive integer, got '$2'"; }

url="${INPUT_URL:-}"
expected="${INPUT_EXPECTED_VERSION:-}"
hook="${INPUT_DEPLOY_HOOK:-}"
image="${INPUT_IMAGE:-}"
image_param="${INPUT_IMAGE_PARAM:-imgURL}"
path="${INPUT_VERSION_PATH:-/version}"
field="${INPUT_VERSION_FIELD-version}"
timeout="${INPUT_TIMEOUT:-600}"
interval="${INPUT_INTERVAL:-10}"
consecutive="${INPUT_CONSECUTIVE:-1}"

[[ "$url" =~ ^https?:// ]] || err "url must start with http:// or https://"
[ -n "$expected" ] || err "expected-version is required"
int timeout "$timeout"; int interval "$interval"; int consecutive "$consecutive"
[ -z "$image" ] || [ -n "$hook" ] || err "image was given but deploy-hook is empty"
command -v jq >/dev/null || err "jq is required"
target="${url%/}/${path#/}"

if [ -n "$hook" ]; then
  echo "::add-mask::$hook"
  [[ "$hook" =~ ^https?:// ]] || err "deploy-hook must be an http(s) URL"
  call="$hook"
  if [ -n "$image" ]; then
    sep='?'; [[ "$call" == *\?* ]] && sep='&'
    call="${call}${sep}${image_param}=$(jq -rn --arg v "$image" '$v|@uri')"
    log "Deploying image $image"
  else
    log "Triggering deploy hook"
  fi
  # Never echo the hook or curl's error text (it contains the URL).
  if ! code=$(curl -sS -o /dev/null -w '%{http_code}' -X POST --max-time 30 \
      --retry 3 --retry-all-errors --retry-delay 5 "$call" 2>/dev/null); then
    err "deploy hook request failed (network error)"
  fi
  [[ "$code" =~ ^2 ]] || err "deploy hook returned HTTP $code"
  log "Deploy hook accepted (HTTP $code)"
fi

read_version() {
  local body
  body=$(curl -fsS --max-time 30 -H 'Accept: application/json' "$target" 2>/dev/null) || return 1
  if [ -z "$field" ]; then
    printf '%s' "$body" | tr -d '\r' | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//'
  else
    printf '%s' "$body" | jq -er --arg f "$field" 'getpath($f | split(".")) | select(. != null) | tostring' 2>/dev/null
  fi
}

log "Waiting up to ${timeout}s for $target to report '$expected'"
start=$(date +%s)
deadline=$((start + timeout))
streak=0
last="(no response yet)"
while :; do
  if current=$(read_version); then
    if [ "$current" != "$last" ]; then log "  $(( $(date +%s) - start ))s: serving '$current'"; fi
    last="$current"
    if [ "$current" = "$expected" ]; then
      streak=$((streak + 1))
      if [ "$streak" -ge "$consecutive" ]; then break; fi
    else
      streak=0
    fi
  else
    if [ "$last" != "(unreachable)" ]; then log "  $(( $(date +%s) - start ))s: unreachable or unexpected response"; fi
    last="(unreachable)"
    streak=0
  fi
  [ "$(date +%s)" -lt "$deadline" ] || err "timed out after ${timeout}s: expected '$expected', last saw '$last'"
  sleep "$interval"
done

elapsed=$(( $(date +%s) - start ))
log "Verified: $target reports '$current' (${elapsed}s)"
{ echo "version=$current"; echo "elapsed-seconds=$elapsed"; } >> "$OUT"
echo "### Deployed and verified \`$current\` in ${elapsed}s" >> "$SUMMARY"
