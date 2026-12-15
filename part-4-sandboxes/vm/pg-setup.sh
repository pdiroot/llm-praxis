#!/usr/bin/env bash
# Installs the persona keys and the playground CA from the mounted /pg folder.
set -euo pipefail

# Host keys live in the /etc/ssh volume, so each VM keeps its own.
ssh-keygen -A

for user in engineer agent; do
  install -d -m 700 -o "${user}" -g "${user}" "/home/${user}/.ssh"
  install -m 600 -o "${user}" -g "${user}" "/pg/ssh/${user}.pub" "/home/${user}/.ssh/authorized_keys"
done

cp /pg/tls/ca.crt /usr/local/share/ca-certificates/playground-ca.crt
update-ca-certificates
