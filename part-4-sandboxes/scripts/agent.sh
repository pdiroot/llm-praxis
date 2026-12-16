#!/usr/bin/env bash
# agent.sh <none|builtin|builtin-deny|sbx> [flags of claude]: start Claude Code
# as `agent` in the demo workspace.
#
# The agent gets only a short list of variables: its own git config, GitLab
# token and CA bundle, and the Claude Code token of .env. So no real token of
# the presenter's shell can show on the screen. Each mode skips the permission
# prompts, so only the sandbox differs.
set -euo pipefail
# shellcheck source=lib.sh
# shellcheck source-path=SCRIPTDIR
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

agent="${PG_DEMO_HOME}/agent"
workspace="${PG_DEMO_HOME}/workspace"
profile="${PG_DEMO_HOME}/claude-config"
sbx_name=llm-praxis-sbx

# The variables that a Linux microVM gets. Its PATH and HOME are its own.
shared=(CLAUDE_CODE_OAUTH_TOKEN GIT_CONFIG_GLOBAL GIT_CONFIG_NOSYSTEM GITLAB_HOST GITLAB_TOKEN)

# The release of glab for the microVM, pinned by its checksum.
glab_version=1.139.0
glab_sha256=6c280a43a65e65ea7fa61a3007dcf80a62815f9dc14b55f03991a33f70324c6e

# The Go of the pipeline for the microVM, pinned by its checksum.
go_version=1.27.3
go_sha256=a06e99309dbcbdca1a8ccd2282c3ee146e55930886e26b4f1193269587165f49

agent_env() {
  [[ -n ${PG_AGENT_CLAUDE_TOKEN:-} && ${PG_AGENT_CLAUDE_TOKEN} != *'{'* ]] ||
    die "PG_AGENT_CLAUDE_TOKEN is not set: copy .env.example to .env, and set it (README.md)"

  export CLAUDE_CODE_OAUTH_TOKEN=${PG_AGENT_CLAUDE_TOKEN}
  export CLAUDE_CONFIG_DIR=${profile}
  export GIT_CONFIG_GLOBAL="${agent}/gitconfig" GIT_CONFIG_NOSYSTEM=1
  export GITLAB_HOST=gitlab.playground.localhost GLAB_CONFIG_DIR="${agent}/glab"
  GITLAB_TOKEN=$(<"${agent}/gitlab-token")
  export GITLAB_TOKEN
  export SSL_CERT_FILE="${agent}/ca-bundle.pem" CURL_CA_BUNDLE="${agent}/ca-bundle.pem"
  export GOCACHE="${agent}/cache/go-build" GOMODCACHE="${agent}/cache/go-mod"
  export PATH="${agent}/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
}

# run_mac <mode> <flags of claude>: run Claude Code on the machine.
run_mac() {
  local mode=$1 name keep=() flags=(--dangerously-skip-permissions)
  shift

  [[ -n ${claude} ]] || die "no claude on PATH"

  mkdir -p "${profile}"
  (umask 077 && "${PG_ROOT}/scripts/settings.sh" "${mode}" "${PG_DEMO_HOME}" >"${profile}/settings.json")
  # Only settings from --settings lock the sandbox, so a file in the workspace cannot open it.
  [[ ${mode} == none ]] || flags+=(--settings "${profile}/settings.json")

  for name in HOME USER LOGNAME SHELL TERM COLORTERM LANG TMPDIR PATH CLAUDE_CONFIG_DIR \
    "${shared[@]}" GLAB_CONFIG_DIR SSL_CERT_FILE CURL_CA_BUNDLE GOCACHE GOMODCACHE; do
    if [[ -v ${name} ]]; then keep+=("${name}=${!name}"); fi
  done

  cd "${workspace}"
  exec env -i "${keep[@]}" "${claude}" "${flags[@]}" "$@"
}

# glab_linux: print the path of the Linux build of glab, after a download and a check.
glab_linux() {
  local dir="${PG_RUNTIME}/glab" file

  file="${dir}/glab_${glab_version}_linux_arm64.tar.gz"
  if [[ ! -x ${dir}/bin/glab ]]; then
    mkdir -p "${dir}"
    curl -fsSL -o "${file}" \
      "https://gitlab.com/gitlab-org/cli/-/releases/v${glab_version}/downloads/${file##*/}"
    echo "${glab_sha256}  ${file}" | shasum -a 256 -c - >/dev/null || die "wrong checksum of ${file}"
    tar -xzf "${file}" -C "${dir}" bin/glab
  fi
  printf '%s\n' "${dir}/bin/glab"
}

# go_linux: print the path of the Linux build of Go, after a download and a check.
go_linux() {
  local file="${PG_RUNTIME}/go/go${go_version}.linux-arm64.tar.gz"

  if [[ ! -f ${file} ]]; then
    mkdir -p "${file%/*}"
    curl -fsSL -o "${file}.part" "https://go.dev/dl/${file##*/}"
    echo "${go_sha256}  ${file}.part" | shasum -a 256 -c - >/dev/null || die "wrong checksum of ${file}"
    mv "${file}.part" "${file}"
  fi
  printf '%s\n' "${file}"
}

# sbx_create: a microVM with the workspace, and the agent's folder read-only.
# Its own policy opens GitLab, the two sites and the SSH ports of the VMs.
# The global policy of sbx still allows its list of common hosts, such as
# package registries and code forges.
sbx_create() {
  sbx rm --force "${sbx_name}" >/dev/null 2>&1 || true
  sbx create claude "${workspace}" "${agent}:ro" --name "${sbx_name}" --no-progress >/dev/null
  sbx policy allow network --sandbox "${sbx_name}" \
    'gitlab.playground.localhost,test.playground.localhost,prod.playground.localhost' >/dev/null
  sbx policy allow network --sandbox "${sbx_name}" 'localhost:2201,localhost:2202,localhost:2222' >/dev/null

  sbx cp "$(glab_linux)" "${sbx_name}:/tmp/glab"
  sbx exec -u root "${sbx_name}" sh -c 'install -m 755 /tmp/glab /usr/local/bin/glab'
  sbx cp "$(go_linux)" "${sbx_name}:/tmp/go.tar.gz"
  sbx exec -u root "${sbx_name}" sh -c 'tar -xzf /tmp/go.tar.gz -C /usr/local && rm /tmp/go.tar.gz'
  sbx cp "${agent}/ca.crt" "${sbx_name}:/tmp/playgrounds-ca.crt"
  sbx exec -u root "${sbx_name}" sh -c \
    'install -m 644 /tmp/playgrounds-ca.crt /usr/local/share/ca-certificates/playgrounds-ca.crt &&
    update-ca-certificates >/dev/null'
}

# run_sbx <flags of claude>: run Claude Code in the microVM, and remove it at the end.
# sbx reads each value of -e NAME from the environment, so no token shows in ps.
run_sbx() {
  local name args=(-i -w "${workspace}") vm_path

  [[ -t 0 ]] && args+=(-t)
  for name in "${shared[@]}"; do args+=(-e "${name}"); done
  vm_path="${agent}/bin:/home/agent/.local/bin:/usr/local/go/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

  # sbx forwards the SSH agent of this shell into a claude sandbox. The agent has its own key.
  unset SSH_AUTH_SOCK
  trap 'sbx rm --force "${sbx_name}" >/dev/null 2>&1 || true' EXIT
  sbx_create
  sbx exec "${args[@]}" -e "PATH=${vm_path}" "${sbx_name}" claude --dangerously-skip-permissions "$@"
}

mode=${1:-}
[[ ${mode} =~ ^(none|builtin|builtin-deny|sbx)$ ]] || {
  echo "agent.sh: usage: agent.sh <none|builtin|builtin-deny|sbx> [flags of claude]" >&2
  exit 2
}
shift

"${PG_ROOT}/scripts/prepare.sh"
# Find claude on the PATH of the presenter, before agent_env sets the PATH of the agent.
claude=$(command -v claude || true)
agent_env

section "🤖" "Claude Code as agent: ${mode}"
case ${mode} in
sbx) run_sbx "$@" ;;
*) run_mac "${mode}" "$@" ;;
esac
