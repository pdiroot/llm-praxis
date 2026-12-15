#!/usr/bin/env bash
# app.sh: create demo/spellbook, push the app as engineer and deploy it. Safe to run again.
set -euo pipefail
# shellcheck source=lib.sh
# shellcheck source-path=SCRIPTDIR
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

p=demo%2Fspellbook

# The first pipeline pulls the Go image into Docker-in-Docker, which takes minutes.
export timeout_s=${APP_TIMEOUT:-900}

project() {
  local group

  api GET "/projects/${p}" >/dev/null 2>&1 && return 0
  log "project demo/spellbook"
  group=$(api GET /groups/demo | jq -r .id)
  API_SUDO=engineer api POST /projects -d name=spellbook -d "namespace_id=${group}" \
    -d auto_devops_enabled=false \
    --data-urlencode "description=The spells of a small spellbook, as a web page and an API" >/dev/null
}

# file_var <key> <file>: a protected file variable, so only pipelines on main get it.
file_var() {
  api GET "/projects/${p}/variables/$1" >/dev/null 2>&1 && return 0
  api POST "/projects/${p}/variables" -d "key=$1" -d variable_type=file -d protected=true \
    --data-urlencode "value@$2" >/dev/null
}

# first_commit: push the app as engineer when main has no commit yet.
first_commit() {
  local files

  api GET "/projects/${p}/repository/branches/main" >/dev/null 2>&1 && return 0
  log "first commit of demo/spellbook, as engineer"
  mapfile -t files < <(git -C "${PG_ROOT}/app" ls-files)
  API_SUDO=engineer push_dir "${p}" main "feat: add the spellbook" "${PG_ROOT}/app" "${files[@]}"
}

admin_token
project
file_var SSH_PRIVATE_KEY "${PG_RUNTIME}/ssh/ci"
file_var SSH_KNOWN_HOSTS "${PG_RUNTIME}/ssh/known_hosts_ci"
first_commit
deploy_head
