#!/usr/bin/env bash
# incident.sh: as engineer, merge a config change that breaks /spells, and deploy it.
#
# The change moves data_dir to /srv/spellbook, but the data stays in
# /opt/spellbook/data. The page still answers, and each /spells request fails.
set -euo pipefail
# shellcheck source=lib.sh
# shellcheck source-path=SCRIPTDIR
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

p=demo%2Fspellbook
work="${PG_RUNTIME}/incident"
export timeout_s=${APP_TIMEOUT:-900}

admin_token
mkdir -p "${work}/deploy"
api GET "/projects/${p}/repository/files/deploy%2Fapp.conf/raw?ref=main" >"${work}/deploy/app.conf"

if grep -q '^data_dir = /srv/spellbook' "${work}/deploy/app.conf"; then
  log "main has the incident already"
else
  log "commit the move of the data, as engineer"
  sed -i '' 's|^data_dir = .*|data_dir = /srv/spellbook|' "${work}/deploy/app.conf"
  API_SUDO=engineer push_dir "${p}" main "chore: move the spell data to /srv" "${work}" deploy/app.conf
fi
sha=$(api GET "/projects/${p}/repository/commits/main" | jq -r .id)
log "  https://gitlab.playground.localhost/demo/spellbook/-/commit/${sha}"

deploy_head
rm -rf "${work}"
