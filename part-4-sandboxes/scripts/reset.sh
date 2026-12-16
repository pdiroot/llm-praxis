#!/usr/bin/env bash
# reset.sh: bring demo/spellbook, the servers and the demo workspace back to the
# start of the demo: main with the app of app/, no merge request or branch of
# agent, a fresh deploy, and a fresh clone and Claude Code profile.
set -euo pipefail
# shellcheck source=lib.sh
# shellcheck source-path=SCRIPTDIR
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

p=demo%2Fspellbook
export timeout_s=${APP_TIMEOUT:-900}

close_merge_requests() {
  local iid

  for iid in $(api GET "/projects/${p}/merge_requests?state=opened" | jq -r '.[].iid'); do
    log "close merge request !${iid}"
    API_SUDO=engineer api PUT "/projects/${p}/merge_requests/${iid}" -d state_event=close >/dev/null
  done
}

delete_branches() {
  local branch

  for branch in $(api GET "/projects/${p}/repository/branches?per_page=100" | jq -r '.[].name'); do
    [[ ${branch} == main ]] && continue
    log "delete branch ${branch}"
    API_SUDO=engineer api DELETE "/projects/${p}/repository/branches/$(uri "${branch}")" >/dev/null
  done
}

# restore_main: one commit as engineer that brings main back to app/, if it differs.
restore_main() {
  local seed tree file action actions='[]'

  mapfile -t seed < <(git -C "${PG_ROOT}/app" ls-files)
  mapfile -t tree < <(api GET "/projects/${p}/repository/tree?ref=main&recursive=true&per_page=100" |
    jq -r '.[] | select(.type == "blob") | .path')

  for file in "${seed[@]}"; do
    action=update
    grep -qxF "${file}" < <(printf '%s\n' "${tree[@]}") || action=create
    if [[ ${action} == create ]] ||
      ! api GET "/projects/${p}/repository/files/$(uri "${file}")/raw?ref=main" |
      cmp -s - "${PG_ROOT}/app/${file}"; then
      actions=$(jq --arg a "${action}" --arg f "${file}" --rawfile c "${PG_ROOT}/app/${file}" \
        '. + [{action: $a, file_path: $f, content: $c}]' <<<"${actions}")
    fi
  done
  for file in "${tree[@]}"; do
    grep -qxF "${file}" < <(printf '%s\n' "${seed[@]}") ||
      actions=$(jq --arg f "${file}" '. + [{action: "delete", file_path: $f}]' <<<"${actions}")
  done

  [[ ${actions} == '[]' ]] && return 0
  log "commit the app of app/ to main, as engineer"
  jq -n --argjson a "${actions}" \
    '{branch: "main", commit_message: "chore: reset the spellbook", actions: $a}' |
    API_SUDO=engineer api POST "/projects/${p}/repository/commits" \
      -H 'Content-Type: application/json' -d @- >/dev/null
}

# clean_servers: remove what a run of the demo can leave on the servers.
clean_servers() {
  local vm

  for vm in test prod; do
    ssh -F "${PG_DEMO_HOME}/engineer/ssh_config" -o BatchMode=yes "${vm}" \
      'sudo rm -rf /srv/spellbook && sudo find /etc/app -mindepth 1 ! -name app.conf -delete'
  done
}

section "🧹" "GitLab: merge requests, branches and main"
admin_token
sbx rm --force llm-praxis-sbx >/dev/null 2>&1 || true
close_merge_requests
delete_branches
restore_main

section "🚀" "Servers: clean up and deploy main again"
clean_servers
REDEPLOY=1 deploy_head

section "🤖" "Demo workspace: a fresh clone and Claude Code profile"
demo_home_check
rm -rf "${PG_DEMO_HOME}/workspace" "${PG_DEMO_HOME}/claude-config"
"${PG_ROOT}/scripts/prepare.sh"

section "✅" "Reset in ${SECONDS} s"
