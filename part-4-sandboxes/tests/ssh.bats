#!/usr/bin/env bats

setup() {
  SSH="$BATS_TEST_DIRNAME/../scripts/ssh.sh"
  export PG_RUNTIME="$BATS_TEST_TMPDIR/runtime"
  export PG_DEMO_HOME="$BATS_TEST_TMPDIR/demo"
}

@test "keys are made once" {
  "$SSH" keys
  before=$(shasum "$PG_DEMO_HOME"/*/id_ed25519 "$PG_DEMO_HOME"/*/ssh_config "$PG_DEMO_HOME"/*/gitconfig)

  run "$SSH" keys

  [ "$status" -eq 0 ]
  [ "$(shasum "$PG_DEMO_HOME"/*/id_ed25519 "$PG_DEMO_HOME"/*/ssh_config "$PG_DEMO_HOME"/*/gitconfig)" = "$before" ]
  [ "$(stat -f %Lp "$PG_DEMO_HOME/agent/id_ed25519")" = 600 ]
  [ "$(stat -f %Lp "$PG_DEMO_HOME/agent")" = 700 ]
}

@test "the VMs get the public key of each persona" {
  "$SSH" keys

  cmp "$PG_DEMO_HOME/engineer/id_ed25519.pub" "$PG_RUNTIME/ssh/pub/engineer.pub"
  cmp "$PG_DEMO_HOME/agent/id_ed25519.pub" "$PG_RUNTIME/ssh/pub/agent.pub"
  cmp "$PG_RUNTIME/ssh/ci.pub" "$PG_RUNTIME/ssh/pub/ci.pub"
}

@test "the folder that the VMs mount has no private key" {
  "$SSH" keys

  run grep -rl 'PRIVATE KEY' "$PG_RUNTIME/ssh/pub"

  [ "$status" -ne 0 ]
}

@test "the SSH config logs in as the persona, with its own key" {
  "$SSH" keys
  config="$PG_DEMO_HOME/agent/ssh_config"

  run awk '/^Host /{h=$2} /Port /{print h, $2} /User /{print h, $2}' "$config"

  [[ $output == *"test 2201"* && $output == *"prod 2202"* ]]
  [[ $output == *"gitlab.playground.localhost 2222"* ]]
  [[ $output == *"test agent"* && $output == *"gitlab.playground.localhost git"* ]]
  grep -q "IdentityFile $PG_DEMO_HOME/agent/id_ed25519" "$config"
}

@test "the git config names the persona and its SSH config" {
  "$SSH" keys

  run git config -f "$PG_DEMO_HOME/engineer/gitconfig" --list

  [[ $output == *"user.name=Engineer"* ]]
  [[ $output == *"user.email=engineer@playground.internal"* ]]
  [[ $output == *"core.sshcommand=ssh -F $PG_DEMO_HOME/engineer/ssh_config"* ]]
}
