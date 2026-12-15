#!/usr/bin/env bash
# bootstrap.sh: configure the running GitLab and register the runner. Safe to run again.
#
# GitLab gets the users `engineer` and `agent`, each with its SSH key and an API
# token, and the group `demo`: `engineer` is a Maintainer, `agent` a Developer.
# The SSH key also signs the commits of its persona, so GitLab shows them as verified.
set -euo pipefail
# shellcheck source=lib.sh
# shellcheck source-path=SCRIPTDIR
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

cd "${PG_ROOT}"
compose=(docker compose -f "${PG_ROOT}/compose.yaml")
traefik_ip=172.30.42.250 test_ip=172.30.42.251 prod_ip=172.30.42.252

# The GitLab access levels of the group members.
maintainer=40 developer=30

# Auto DevOps would start pipelines that never finish and hold the runner.
no_auto_devops() {
  api PUT /application/settings -d auto_devops_enabled=false >/dev/null
}

# user_id <username>: the id of a user, empty when the user is missing.
user_id() {
  api GET "/users?username=$1" | jq -r '.[0].id // empty'
}

# persona_user <username>: create the user unless it exists, and add its SSH key.
persona_user() {
  local id keys

  id=$(user_id "$1")
  if [[ -z ${id} ]]; then
    log "user $1"
    id=$(api POST /users -d "username=$1" -d "name=${1^}" -d "email=$1@playground.internal" \
      -d password='P@ssw0rd' -d skip_confirmation=true | jq -r .id)
  fi

  keys=$(api GET "/users/${id}/keys" | jq length)
  if [[ ${keys} -eq 0 ]]; then
    api POST "/users/${id}/keys" -d title=mac -d usage_type=auth_and_signing \
      --data-urlencode "key@${PG_DEMO_HOME}/$1/id_ed25519.pub" >/dev/null
  fi
}

# token_works <username>: 0 when the token file of the persona logs in as that user.
token_works() {
  local file="${PG_DEMO_HOME}/$1/gitlab-token" login

  [[ -s ${file} ]] || return 1
  login=$(curl -sS --max-time 30 --fail --cacert "${PG_CA_DIR}/ca.crt" -H @- \
    https://gitlab.playground.localhost/api/v4/user <<<"PRIVATE-TOKEN: $(<"${file}")" |
    jq -r .username) || return 1
  [[ ${login} == "$1" ]]
}

# persona_token <username>: give the user a new API token unless its token file works.
persona_token() {
  local file="${PG_DEMO_HOME}/$1/gitlab-token" token

  token_works "$1" && return 0
  log "token of $1"
  token=$(api POST "/users/$(user_id "$1")/personal_access_tokens" -d name=demo \
    -d 'scopes[]=api' -d "expires_at=$(date -v+14d +%F)" | jq -r .token)
  [[ -n ${token} && ${token} != null ]] || die "no token for $1"
  (umask 077 && printf '%s\n' "${token}" >"${file}")
}

# demo_group: create the group `demo` unless it exists, and print its id.
demo_group() {
  local id

  id=$(api GET /groups/demo 2>/dev/null | jq -r '.id // empty') || true
  if [[ -z ${id} ]]; then
    log "group demo"
    id=$(api POST /groups -d name=demo -d path=demo -d visibility=private | jq -r .id)
  fi
  printf '%s\n' "${id}"
}

# member <group> <username> <level>: add the user to the group, or set its level.
member() {
  local id

  id=$(user_id "$2")
  if api GET "/groups/$1/members/${id}" >/dev/null 2>&1; then
    api PUT "/groups/$1/members/${id}" -d "access_level=$3" >/dev/null
  else
    api POST "/groups/$1/members" -d "user_id=${id}" -d "access_level=$3" >/dev/null
  fi
}

runner() {
  local id ids token

  if grep -q '^\[\[runners\]\]' "${PG_RUNTIME}/runner/config.toml" 2>/dev/null; then return; fi
  log "runner"

  # An earlier run may have made the runner and stopped before it registered.
  ids=$(api GET /runners/all | jq -r '.[].id')
  for id in ${ids}; do api DELETE "/runners/${id}" >/dev/null; done

  token=$(api POST /user/runners -d runner_type=instance_type -d description=playground | jq -r .token)
  [[ -n ${token} && ${token} != null ]] || die "no runner token"

  CI_SERVER_TOKEN=${token} "${compose[@]}" exec -T -e CI_SERVER_TOKEN runner \
    gitlab-runner register --non-interactive \
    --url https://gitlab.playground.internal --clone-url https://gitlab.playground.internal \
    --executor docker --docker-image alpine:3.22 \
    --docker-host tcp://docker:2376 --docker-tlsverify --docker-cert-path /certs/client \
    --tls-ca-file /tls/ca.crt \
    --docker-extra-hosts "gitlab.playground.internal:${traefik_ip}" \
    --docker-extra-hosts "test.playground.internal:${traefik_ip}" \
    --docker-extra-hosts "prod.playground.internal:${traefik_ip}" \
    --docker-extra-hosts "test-ssh:${test_ip}" --docker-extra-hosts "prod-ssh:${prod_ip}" >/dev/null
}

log "admin token"
admin_token
log "settings: Auto DevOps off"
no_auto_devops

for persona in engineer agent; do
  log "user ${persona}: check"
  persona_user "${persona}"
  persona_token "${persona}"
done

log "group demo: check"
group=$(demo_group)
member "${group}" engineer "${maintainer}"
member "${group}" agent "${developer}"

log "runner: check"
runner
log "bootstrap done"
