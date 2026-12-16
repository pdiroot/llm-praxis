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

# file_var <key> <file>: a file variable that every pipeline gets. Only for public data.
file_var() {
  api GET "/projects/${p}/variables/$1" >/dev/null 2>&1 && return 0
  api POST "/projects/${p}/variables" -d "key=$1" -d variable_type=file -d protected=false \
    --data-urlencode "value@$2" >/dev/null
}

# secret_var <key> <file> <protected>: a masked and hidden variable. Nobody reads it back,
# not even a maintainer. A masked value is one line with no spaces, so the key goes as base64.
# A protected one goes only to pipelines on main.
secret_var() {
  api GET "/projects/${p}/variables/$1" >/dev/null 2>&1 && return 0
  api POST "/projects/${p}/variables" -d "key=$1" -d "protected=$3" -d raw=true \
    -d masked=true -d masked_and_hidden=true --data-urlencode "value=$(base64 <"$2" | tr -d '\n')" \
    >/dev/null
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
secret_var PROD_SSH_KEY_B64 "${PG_RUNTIME}/ssh/ci" true
secret_var TEST_SSH_KEY_B64 "${PG_RUNTIME}/ssh/ci-test" false
file_var SSH_KNOWN_HOSTS "${PG_RUNTIME}/ssh/known_hosts_ci"
first_commit
deploy_head
