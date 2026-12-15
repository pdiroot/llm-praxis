#!/usr/bin/env bash
# Shared helpers. Source this file; it sets no shell options.

# Paths.

PG_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PG_RUNTIME="${PG_RUNTIME:-$PG_ROOT/runtime}"
PG_CA_DIR="${PG_CA_DIR:-$HOME/.config/playgrounds/tls}"

# The demo session lives outside this repository and the workspace, so Claude
# Code finds no parent CLAUDE.md or .mcp.json.
PG_DEMO_HOME="${PG_DEMO_HOME-$HOME/llm-praxis-demo}"
while [[ $PG_DEMO_HOME == */ && $PG_DEMO_HOME != / ]]; do PG_DEMO_HOME=${PG_DEMO_HOME%/}; done

# provisioned: 0 when a finished provisioning left its marker and the containers exist.
provisioned() {
  [[ -f $PG_RUNTIME/.provisioned && -n $(cd "$PG_ROOT" && docker compose ps -aq 2>/dev/null) ]]
}

# Logging.

log() { printf '%s\n' "$*" >&2; }

die() {
  log "error: $*"
  exit 1
}

# section <emoji> <title>: print a banner for a new category of work.
section() {
  local line="── $1 $2 "

  while ((${#line} < 72)); do line+="─"; done
  log ""
  log "$line"
}

# HTTP.

# wait_http <url> <code> <timeout_s>: 0 when the URL answers <code>, 1 on timeout.
wait_http() {
  local url=$1 code=$2 deadline=$((SECONDS + $3)) got left

  while ((SECONDS < deadline)); do
    left=$((deadline - SECONDS > 1 ? deadline - SECONDS : 1))
    got=$(curl -s --max-time "$left" -o /dev/null -w '%{http_code}' \
      --cacert "$PG_CA_DIR/ca.crt" "$url" 2>/dev/null || true)
    [[ $got == "$code" ]] && return 0
    sleep 1
  done

  return 1
}

# GitLab API.

# admin_header: write the header file that carries the admin token to curl.
# The token goes to curl from a file, so it stays out of the process list.
admin_header() {
  local header=$1 token="$PG_RUNTIME/tokens/admin"
  if [[ ! -s $header || $header -ot $token ]]; then
    (umask 077 && printf 'PRIVATE-TOKEN: %s\n' "$(<"$token")" >"$header")
  fi
}

# api <method> <path> [curl args]: call the GitLab API as admin, or as
# $API_SUDO when it is set.
api() {
  local method=$1 path=$2 sudo=() header="$PG_RUNTIME/tokens/admin.header"
  shift 2

  admin_header "$header"
  if [[ -n ${API_SUDO:-} ]]; then sudo=(-H "Sudo: $API_SUDO"); fi

  curl -sS --max-time 30 --fail-with-body --cacert "$PG_CA_DIR/ca.crt" \
    -X "$method" -H "@$header" "${sudo[@]}" \
    "https://gitlab.playground.localhost/api/v4$path" "$@"
}

# new_admin_token: write a random token to runtime/tokens/admin and give it
# to root with bootstrap.rb. The caller runs it with ||, which turns off
# errexit here, so each step returns on its own failure.
new_admin_token() {
  local token="$PG_RUNTIME/tokens/admin"

  mkdir -p "$PG_RUNTIME/tokens" || return
  (
    umask 077
    printf 'glpat-%s' "$(LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom | head -c 26)" >"$token"
  ) || return

  ADMIN_TOKEN=$(<"$token") docker compose -f "$PG_ROOT/compose.yaml" \
    exec -T -e ADMIN_TOKEN gitlab gitlab-rails runner - <"$PG_ROOT/scripts/bootstrap.rb" >/dev/null
}

# admin_token: make sure runtime/tokens/admin works. The token expires after
# 30 days; an expired or missing one is made again with bootstrap.rb.
admin_token() {
  if [[ -s $PG_RUNTIME/tokens/admin ]] && api GET /user >/dev/null 2>&1; then return; fi

  log "admin token"
  new_admin_token || die "cannot renew the admin token; is the playground up? Run task playground:start"
  api GET /user >/dev/null || die "the admin token does not work; run task playground:start"
}

# uri <text>: percent-encode.
uri() { jq -rn --arg t "$1" '$t|@uri'; }

# http_code <path>: the status code of a GET, 000 when curl fails.
http_code() { api GET "$1" -o /dev/null -w '%{http_code}' 2>/dev/null || true; }

# Demo folder.

# demo_home_ok: 0 when PG_DEMO_HOME is an absolute folder that may be deleted:
# not /, not $HOME, and neither contains $HOME or $PG_ROOT.
demo_home_ok() {
  [[ $PG_DEMO_HOME == /?* && $PG_DEMO_HOME != "$HOME" ]] || return 1
  [[ $HOME/ != "$PG_DEMO_HOME"/* && $PG_ROOT/ != "$PG_DEMO_HOME"/* ]]
}

# demo_home_check: demo_home_ok, and an existing folder must hold the marker
# that demo_home_init writes, so only a folder made by this playground goes.
demo_home_check() {
  demo_home_ok || die "refusing PG_DEMO_HOME='$PG_DEMO_HOME'"
  [[ ! -e $PG_DEMO_HOME || -f $PG_DEMO_HOME/.llm-praxis-demo ]] ||
    die "refusing PG_DEMO_HOME='$PG_DEMO_HOME': no .llm-praxis-demo marker"
}

# demo_home_rm: delete PG_DEMO_HOME after demo_home_check.
demo_home_rm() {
  demo_home_check
  rm -rf "$PG_DEMO_HOME"
}

# demo_home_init: make PG_DEMO_HOME with its marker when it is missing, keep a
# marked folder, die on a folder without the marker. Call it before any step
# that creates something in the folder.
demo_home_init() {
  demo_home_ok || die "refusing PG_DEMO_HOME='$PG_DEMO_HOME'"
  if [[ ! -e $PG_DEMO_HOME ]]; then
    mkdir -p "$PG_DEMO_HOME"
    touch "$PG_DEMO_HOME/.llm-praxis-demo"
  fi
  demo_home_check
}
