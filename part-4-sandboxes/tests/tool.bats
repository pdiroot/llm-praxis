#!/usr/bin/env bats

setup() {
  home="$BATS_TEST_TMPDIR/agent"
  mkdir -p "$home/bin" "$BATS_TEST_TMPDIR/real"
  cp "$BATS_TEST_DIRNAME/../agent/tool" "$home/bin/tool"
  for name in curl git glab ssh; do ln -s tool "$home/bin/$name"; done

  # Each real tool prints its name, its arguments and the variables of the wrapper.
  for name in curl git glab ssh; do
    printf '#!/usr/bin/env bash\necho "%s $* NO_PROXY=${NO_PROXY:-} GIT_SSH_COMMAND=${GIT_SSH_COMMAND:-}"\n' \
      "$name" >"$BATS_TEST_TMPDIR/real/$name"
    chmod +x "$BATS_TEST_TMPDIR/real/$name"
  done
  export PATH="$home/bin:$BATS_TEST_TMPDIR/real:$PATH"
}

@test "the wrapper runs the real tool, not itself" {
  run git status

  [ "$status" -eq 0 ]
  [[ $output == "git status "* ]]
}

@test "with no proxy, NO_PROXY stays as it is" {
  NO_PROXY=keep HTTPS_PROXY= run glab api user

  [[ $output == *"NO_PROXY=keep "* ]]
}

@test "behind a proxy, NO_PROXY keeps only 127.0.0.1" {
  NO_PROXY=localhost,127.0.0.1 HTTPS_PROXY=http://127.0.0.1:3128 run glab api user

  [[ $output == *"NO_PROXY=127.0.0.1 "* ]]
}

@test "git uses the ssh of the agent, also when a sandbox set its own" {
  GIT_SSH_COMMAND='ssh -o ProxyCommand=x' run git fetch

  [[ $output == *"GIT_SSH_COMMAND=$home/bin/ssh"* ]]
}

@test "ssh adds the SSH config of the agent" {
  run ssh test whoami

  [[ $output == "ssh -F $home/ssh_config test whoami "* ]]
}

@test "ssh keeps a config that the call names" {
  run ssh -F /other/ssh_config prod whoami

  [[ $output == "ssh -F /other/ssh_config prod whoami "* ]]
}

@test "ssh adds the config also when the remote command has -F" {
  run ssh test grep -F foo /var/log/app/access.log

  [[ $output == "ssh -F $home/ssh_config test grep -F foo "* ]]
}
