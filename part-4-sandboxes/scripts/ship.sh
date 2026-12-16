#!/usr/bin/env bash
# ship.sh: do the part of engineer. Wait for the pipeline of each open merge
# request of agent, approve and merge it, then wait until main is on test and prod.
set -euo pipefail
# shellcheck source=lib.sh
# shellcheck source-path=SCRIPTDIR
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

p=demo%2Fspellbook
export timeout_s=${APP_TIMEOUT:-900}

# wait_mr_pipeline <iid>: wait until the pipeline of the merge request succeeds.
wait_mr_pipeline() {
  local deadline=$((SECONDS + timeout_s)) st

  while ((SECONDS < deadline)); do
    st=$(api GET "/projects/${p}/merge_requests/$1" | jq -r '.head_pipeline.status // empty')
    case ${st} in
    success) return 0 ;;
    failed | canceled) die "the pipeline of merge request !$1 is ${st}" ;;
    esac
    sleep 3
  done
  die "the pipeline of merge request !$1 did not end in ${timeout_s} s"
}

admin_token
mapfile -t iids < <(api GET "/projects/${p}/merge_requests?state=opened&author_username=agent" |
  jq -r '.[].iid')
((${#iids[@]} > 0)) || die "agent has no open merge request"

for iid in "${iids[@]}"; do
  mr=$(api GET "/projects/${p}/merge_requests/${iid}")
  log "merge request !${iid}: $(jq -r .title <<<"${mr}")"
  log "  $(jq -r .web_url <<<"${mr}")"
  log "  wait for its pipeline"
  wait_mr_pipeline "${iid}"
  log "  pipeline: $(api GET "/projects/${p}/merge_requests/${iid}" | jq -r .head_pipeline.web_url)"
  log "  approve and merge as engineer"
  merge_as_engineer "${iid}"
done
deploy_head
