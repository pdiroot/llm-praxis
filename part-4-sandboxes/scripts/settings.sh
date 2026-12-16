#!/usr/bin/env bash
# settings.sh <none|builtin|builtin-deny> <demo folder>: print the Claude Code
# settings of the agent for one mode.
#
# builtin: each Bash command runs in the built-in sandbox. It reaches only
# GitLab and the two VMs, also with the permission prompts off, and writes only in the working folder and the
# caches of the agent. It reads most of the home folder, also the engineer's
# folder. The file tools run outside the sandbox and can write anywhere.
# builtin-deny: the same, but neither a command nor a file tool can read or
# write outside the working folder and the agent's folder. The rules also
# name the engineer's folder, so the deck can show them.
set -euo pipefail

[[ $# -eq 2 ]] || {
  echo "settings.sh: usage: settings.sh <none|builtin|builtin-deny> <demo folder>" >&2
  exit 2
}
mode=$1 demo=$2

# The filters are jq programs: $demo is a jq variable, not a shell variable.
# A permission rule needs // for an absolute path: one / is relative to the settings file.
# shellcheck disable=SC2016
base='{skipDangerousModePermissionPrompt: true}'
# shellcheck disable=SC2016
sandbox='{sandbox: {
  enabled: true,
  failIfUnavailable: true,
  autoAllowBashIfSandboxed: true,
  allowUnsandboxedCommands: false,
  network: {
    strictAllowlist: true,
    allowedDomains: ["gitlab.playground.localhost", "test.playground.localhost",
      "prod.playground.localhost"]
  },
  filesystem: {allowWrite: [($demo + "/agent/cache"), ($demo + "/agent/glab")]}
}}'
# shellcheck disable=SC2016
deny='{
  sandbox: {filesystem: {denyRead: [($demo + "/engineer")]}},
  permissions: {
    deny: ["Read(/" + $demo + "/engineer/**)", "Edit(/" + $demo + "/engineer/**)"],
    additionalDirectories: [($demo + "/agent")],
    blockReadsOutsideWorkingDirectories: true,
    blockWritesOutsideWorkingDirectories: true
  }
}'

case ${mode} in
none) jq -n "${base}" ;;
builtin) jq -n --arg demo "${demo}" "${base} * ${sandbox}" ;;
builtin-deny) jq -n --arg demo "${demo}" "${base} * ${sandbox} * ${deny}" ;;
*)
  echo "settings.sh: unknown mode '${mode}'" >&2
  exit 2
  ;;
esac
