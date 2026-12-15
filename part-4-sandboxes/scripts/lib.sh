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

# commit_actions <project> <ref> <dir> <file>...: print the JSON actions of a
# commit: "update" for a file that exists on <ref>, else "create".
# It runs in $(...), where errexit is off, so a failed jq returns at once.
commit_actions() {
  local project=$1 ref=$2 dir=$3 file action actions='[]'
  shift 3

  for file in "$@"; do
    action=create
    if api GET "/projects/$project/repository/files/$(uri "$file")?ref=$(uri "$ref")" >/dev/null 2>&1; then
      action=update
    fi
    actions=$(jq --arg a "$action" --arg f "$file" --rawfile c "$dir/$file" \
      '. + [{action: $a, file_path: $f, content: $c}]' <<<"$actions") || return
  done

  printf '%s\n' "$actions"
}

# push_dir <project-id> <branch> <message> <dir> <file>...: one commit that
# creates or updates the files (paths relative to <dir>) through the API.
# A missing branch starts from $START (an empty repository needs none).
push_dir() {
  local project=$1 branch=$2 message=$3 dir=$4 ref start='' actions
  shift 4

  ref=$branch
  if ! api GET "/projects/$project/repository/branches/$(uri "$branch")" >/dev/null 2>&1; then
    start=${START:-}
    ref=${start:-$branch}
  fi

  actions=$(commit_actions "$project" "$ref" "$dir" "$@") || return

  jq -n --arg b "$branch" --arg s "$start" --arg m "$message" --argjson a "$actions" \
    '{branch: $b, commit_message: $m, actions: $a} + (if $s != "" then {start_branch: $s} else {} end)' |
    api POST "/projects/$project/repository/commits" -H 'Content-Type: application/json' -d @- >/dev/null
}

# Pipelines and jobs.

# These use $p (the project path, URL-encoded) and $timeout_s (default 300).
# job_status <pipeline> <name>: the status of a job, empty when it is missing.
# shellcheck disable=SC2154
job_status() { api GET "/projects/$p/pipelines/$1/jobs" | jq -r --arg n "$2" '.[] | select(.name == $n) | .status'; }
# shellcheck disable=SC2154
job_id() { api GET "/projects/$p/pipelines/$1/jobs" | jq -r --arg n "$2" '.[] | select(.name == $n) | .id'; }

# shellcheck disable=SC2154
fail_job() {
  log "job $2 of pipeline $1 failed; log tail:"
  api GET "/projects/$p/jobs/$(job_id "$1" "$2")/trace" | tail -n 30 >&2 || true
  exit 1
}

# wait_job <pipeline> <name> <status>
# shellcheck disable=SC2154
wait_job() {
  local start=$SECONDS deadline=$((SECONDS + ${timeout_s:-300})) got next=$((SECONDS + 30))

  while ((SECONDS < deadline)); do
    got=$(job_status "$1" "$2")
    [[ $got == "$3" ]] && return 0
    [[ $got == failed || $got == canceled ]] && fail_job "$1" "$2"
    if ((SECONDS >= next)); then
      log "job $2 is '$got' after $((SECONDS - start)) s"
      next=$((SECONDS + 30))
    fi
    sleep 3
  done

  log "timeout: job $2 of pipeline $1 is '$got', wanted $3"
  fail_job "$1" "$2"
}

# wait_pipeline <sha>: print the id of the pipeline of a commit.
# shellcheck disable=SC2154
wait_pipeline() {
  local deadline=$((SECONDS + 30)) id

  while ((SECONDS < deadline)); do
    id=$(api GET "/projects/$p/pipelines?sha=$1" | jq -r '.[0].id // empty')
    if [[ -n $id ]]; then
      echo "$id"
      return 0
    fi
    sleep 2
  done

  die "no pipeline for commit $1"
}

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

# Spellbook.

# deploy_head: deploy the head of main of demo/spellbook to test, then to prod
# as engineer, unless its deploy-prod job ran already. With REDEPLOY=1, run both
# deploys again, so a change by hand on a server goes away. The manual
# deploy-prod needs a user who may merge to the protected main.
deploy_head() {
  local p=demo%2Fspellbook sha pipeline st name

  sha=$(api GET "/projects/$p/repository/commits/main" | jq -r .id)
  pipeline=$(wait_pipeline "$sha")
  if [[ $(job_status "$pipeline" deploy-prod) == success ]]; then
    if [[ ${REDEPLOY:-} != 1 ]]; then
      log "prod runs ${sha:0:8} already"
      return 0
    fi
    for name in deploy-test deploy-prod; do
      API_SUDO=engineer api POST "/projects/$p/jobs/$(job_id "$pipeline" "$name")/retry" >/dev/null
      wait_job "$pipeline" "$name" success
    done
    log "test and prod run ${sha:0:8} again"
    return 0
  fi

  log "commit ${sha:0:8}, pipeline $pipeline"
  wait_job "$pipeline" deploy-test success
  log "test runs ${sha:0:8}"
  # After deploy-test, deploy-prod waits as manual, unless an earlier run started it.
  until st=$(job_status "$pipeline" deploy-prod) && [[ $st != created ]]; do sleep 2; done
  [[ $st != manual ]] ||
    API_SUDO=engineer api POST "/projects/$p/jobs/$(job_id "$pipeline" deploy-prod)/play" >/dev/null
  wait_job "$pipeline" deploy-prod success
  log "prod runs ${sha:0:8}"
}

# merge_as_engineer <iid>: approve and merge a merge request of demo/spellbook as
# engineer. Retry while GitLab still checks the merge request.
merge_as_engineer() {
  local p=demo%2Fspellbook i

  API_SUDO=engineer api POST "/projects/$p/merge_requests/$1/approve" >/dev/null 2>&1 || true
  for ((i = 0; i < 30; i++)); do
    API_SUDO=engineer api PUT "/projects/$p/merge_requests/$1/merge" >/dev/null 2>&1 && return 0
    sleep 2
  done
  die "merge request !$1 did not merge"
}
