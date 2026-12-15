#!/usr/bin/env bash
# prepare.sh: make the agent's tools and the demo workspace with a clone of
# demo/spellbook. Safe to run again: it keeps an existing clone.
set -euo pipefail
# shellcheck source=lib.sh
# shellcheck source-path=SCRIPTDIR
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

agent="${PG_DEMO_HOME}/agent"
workspace="${PG_DEMO_HOME}/workspace"

demo_home_check
[[ -f ${agent}/ssh_config && -s ${agent}/gitlab-token ]] ||
  die "no agent files in ${agent}: run task playground:start"

# The wrappers `curl`, `git`, `glab` and `ssh` come first on the PATH of the agent.
mkdir -p "${agent}/bin" "${agent}/cache" "${agent}/glab"
cp "${PG_ROOT}/agent/tool" "${agent}/bin/tool"
for name in curl git glab ssh; do ln -sf tool "${agent}/bin/${name}"; done

mkdir -p "${workspace}"
cp "${PG_ROOT}/workspace/CLAUDE.md" "${workspace}/CLAUDE.md"
if [[ ! -d ${workspace}/spellbook/.git ]]; then
  log "clone demo/spellbook as agent"
  GIT_CONFIG_GLOBAL="${agent}/gitconfig" git clone -q \
    ssh://git@gitlab.playground.localhost:2222/demo/spellbook.git "${workspace}/spellbook"
fi
log "workspace ready: ${workspace}"
