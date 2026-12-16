#!/usr/bin/env bash
# Installs the SSH keys and the playground CA from the mounted /pg folder.
set -euo pipefail

# Host keys live in the /etc/ssh volume, so each VM keeps its own.
ssh-keygen -A

# The pipeline logs in as `deploy`, with a key for each server: ci-test on test, ci on prod.
# So the key of test, which merge requests may use, opens only test.
deploy_key=ci
[[ $(hostname) != test.* ]] || deploy_key=ci-test

for user in engineer agent deploy; do
  key=${user}
  [[ ${user} != deploy ]] || key=${deploy_key}
  install -d -m 700 -o "${user}" -g "${user}" "/home/${user}/.ssh"
  install -m 600 -o "${user}" -g "${user}" "/pg/ssh/${key}.pub" "/home/${user}/.ssh/authorized_keys"
done

cp /pg/tls/ca.crt /usr/local/share/ca-certificates/playground-ca.crt
update-ca-certificates
