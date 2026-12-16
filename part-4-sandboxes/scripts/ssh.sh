#!/usr/bin/env bash
# ssh.sh keys | pin: the files of each persona in the demo folder.
#
# Each persona, `engineer` and `agent`, gets a folder in $PG_DEMO_HOME with its
# own SSH key, SSH client config, git config and pinned host keys. The pipeline
# gets its own key, `ci`, in runtime/ssh. The VMs get only runtime/ssh/pub.
set -euo pipefail
# shellcheck source=lib.sh
# shellcheck source-path=SCRIPTDIR
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

personas=(engineer agent)

# ssh_config <persona> <dir>: one host entry for each VM and for GitLab.
# The two Match blocks come first, because the first value of an option wins.
ssh_config() {
  cat <<CONF
# Behind the built-in sandbox of Claude Code, reach each host through its proxy.
Match exec "test -n \"\$SRT_SSH_PROXY_COMMAND\""
  ProxyCommand /bin/sh -c 'eval "\$SRT_SSH_PROXY_COMMAND"' sh %h %p

# In a microVM of Docker Sandboxes, the ports of the machine are on host.docker.internal.
Match exec "getent hosts host.docker.internal >/dev/null 2>&1"
  HostName host.docker.internal

Host test test.playground.localhost
  HostName test.playground.localhost
  Port 2201
  User $1
  IdentityFile $2/id_ed25519
  IdentitiesOnly yes
  UserKnownHostsFile $2/known_hosts

Host prod prod.playground.localhost
  HostName prod.playground.localhost
  Port 2202
  User $1
  IdentityFile $2/id_ed25519
  IdentitiesOnly yes
  UserKnownHostsFile $2/known_hosts

Host gitlab.playground.localhost
  HostName gitlab.playground.localhost
  Port 2222
  User git
  IdentityFile $2/id_ed25519
  IdentitiesOnly yes
  UserKnownHostsFile $2/known_hosts
CONF
}

# git_config <persona> <dir>: the identity of the persona, its SSH config for git,
# and its key, which signs each commit.
git_config() {
  local name
  name="$(tr '[:lower:]' '[:upper:]' <<<"${1:0:1}")${1:1}"

  cat <<CONF
[user]
  name = ${name}
  email = $1@playground.internal
  signingkey = $2/id_ed25519.pub
[core]
  sshCommand = ssh -F $2/ssh_config
[gpg]
  format = ssh
[commit]
  gpgsign = true
CONF
}

keys() {
  local persona dir key

  demo_home_init
  mkdir -p "${PG_RUNTIME}/ssh/pub"
  for key in ci ci-test; do
    [[ -e ${PG_RUNTIME}/ssh/${key} ]] ||
      ssh-keygen -q -t ed25519 -N '' -C "${key}@playground" -f "${PG_RUNTIME}/ssh/${key}"
    [[ -e ${PG_RUNTIME}/ssh/${key}.pub ]] ||
      ssh-keygen -y -f "${PG_RUNTIME}/ssh/${key}" >"${PG_RUNTIME}/ssh/${key}.pub"
    cp "${PG_RUNTIME}/ssh/${key}.pub" "${PG_RUNTIME}/ssh/pub/${key}.pub"
  done

  for persona in "${personas[@]}"; do
    dir="${PG_DEMO_HOME}/${persona}"
    mkdir -p "${dir}"
    chmod 700 "${dir}"

    [[ -e ${dir}/id_ed25519 ]] ||
      ssh-keygen -q -t ed25519 -N '' -C "${persona}@playground" -f "${dir}/id_ed25519"
    [[ -e ${dir}/id_ed25519.pub ]] ||
      ssh-keygen -y -f "${dir}/id_ed25519" >"${dir}/id_ed25519.pub"
    cp "${dir}/id_ed25519.pub" "${PG_RUNTIME}/ssh/pub/${persona}.pub"
    ssh_config "${persona}" "${dir}" >"${dir}/ssh_config"
    git_config "${persona}" "${dir}" >"${dir}/gitconfig"

    # The trusted roots of macOS and the root CA of the playgrounds, for curl and glab.
    cat /etc/ssl/cert.pem "${PG_CA_DIR}/ca.crt" >"${dir}/ca-bundle.pem"
    cp "${PG_CA_DIR}/ca.crt" "${dir}/ca.crt"
  done
}

# hostkey <service> <path>: the ed25519 host key of a running container, "type base64".
hostkey() {
  docker compose -f "${PG_ROOT}/compose.yaml" exec -T "$1" cat "$2" | cut -d' ' -f1,2
}

pin() {
  local test prod gitlab persona

  test=$(hostkey test /etc/ssh/ssh_host_ed25519_key.pub)
  prod=$(hostkey prod /etc/ssh/ssh_host_ed25519_key.pub)
  gitlab=$(hostkey gitlab /etc/gitlab/ssh_host_ed25519_key.pub)
  [[ -n ${test} && -n ${prod} && -n ${gitlab} ]] || die "a host key is empty"

  for persona in "${personas[@]}"; do
    cat >"${PG_DEMO_HOME}/${persona}/known_hosts" <<KH
[test.playground.localhost]:2201 ${test}
[prod.playground.localhost]:2202 ${prod}
[gitlab.playground.localhost]:2222 ${gitlab}
[host.docker.internal]:2201 ${test}
[host.docker.internal]:2202 ${prod}
[host.docker.internal]:2222 ${gitlab}
KH
  done

  # The CI jobs reach the VMs by the names that the runner gives them.
  cat >"${PG_RUNTIME}/ssh/known_hosts_ci" <<KH
test-ssh ${test}
prod-ssh ${prod}
KH
}

case "${1:-}" in
keys) keys ;;
pin) pin ;;
*) die "usage: ssh.sh keys|pin" ;;
esac
