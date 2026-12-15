# Part 4: Least Privilege and Sandboxes

This playground is a small company on a Mac: a GitLab, a runner, an HTTPS
proxy and two servers, `test` and `prod`. Two personas work in it, a human
`engineer` and an AI `agent`. Each persona has its own accounts and keys, with
only the rights that its work needs.

The session shows two layers. Least privilege comes first: the agent gets
narrow rights everywhere. A sandbox comes next: it keeps the agent away from
the files of the engineer.

## The Personas

| Persona | GitLab group `demo` | On `test` and `prod` |
|---|---|---|
| `engineer` | Maintainer | Full `sudo` |
| `agent` | Developer | No `sudo`, reads the app logs and the journal |

Two more accounts are on each server:

- `app` runs the app and owns its logs in `/var/log/app`. It has no login.
- `deploy` is the account of the pipeline. It may run only
  `/usr/local/sbin/deploy-app` with `sudo`.

The `agent` account reads the logs through the group `app` and the journal
through the group `systemd-journal`.

## The App

Spellbook is a web page and a JSON API with 30 spells. Its source is in
`app/`, and `task playground:start` pushes it to `demo/spellbook` as
`engineer`. The pipeline tests and builds it, deploys it to `test`, and a
maintainer starts the deploy to `prod` by hand. `app/README.md` describes
the app and the license of the spells.

On the servers, the app runs as `app` on port 8080, behind the HTTPS proxy.
The config `/etc/app/app.conf` belongs to root. `deploy-app` and the systemd
unit are part of the server image, so a commit cannot change what root runs.

`task demo:incident` commits a config change as `engineer` and deploys it:
`data_dir` moves to `/srv/spellbook`, but the data stays in
`/opt/spellbook/data`. Then the page and `/healthz` answer, and each
`/spells` request fails with HTTP 500. The access log and the journal show
the cause.

Each persona has a folder in `~/llm-praxis-demo` with its own files:

| File | What it is |
|---|---|
| `id_ed25519` | The SSH key for GitLab and the servers |
| `ssh_config` | The SSH client config: the hosts `test`, `prod` and GitLab |
| `known_hosts` | The pinned host keys of the servers and GitLab |
| `gitconfig` | The git identity, and `core.sshCommand` with the persona's config |
| `gitlab-token` | A GitLab token with the `api` scope, valid for 14 days |

The GitLab password of `root`, `engineer` and `agent` is `P@ssw0rd`.

## What You Need

- A Mac on Apple silicon.
- Docker Desktop, running, with at least 8 GB of memory. GitLab alone uses
  approximately 4 GB.
- `task`, `jq`, `openssl`, `git`, `curl`, `ssh` and `ssh-keygen`.
- Free local ports: 80, 443, 2222, 2201 and 2202.
- The free network `172.30.42.0/24`. A VPN can use the same network.

Parts 2 and 3 use the same ports, network and host names. Stop them before you
start this part.

## Run the Playground

Run each command in `part-4-sandboxes`:

```shell
task playground:start
ssh -F ~/llm-praxis-demo/agent/ssh_config test
GIT_CONFIG_GLOBAL=~/llm-praxis-demo/agent/gitconfig git config user.name
```

1. `task playground:start` builds and starts everything, and deploys the app.
   GitLab alone needs approximately 2 minutes. The first pipeline pulls the
   Go image, which can take some minutes more.
2. When macOS asks for the admin password, enter it. The script then trusts
   the local root certificate in the System keychain. It asks one time only.
3. `ssh` logs in to `test` as `agent`. There, `sudo -n true` fails, and
   `ls /var/log/app` works.
4. The git config prints `Agent`.

## Tasks

| Task | What it does |
|---|---|
| `playground:start` | Provision a new playground, or resume a stopped one |
| `playground:stop` | Stop the containers and keep the data |
| `playground:status` | Show the containers and the answer of GitLab |
| `demo:incident` | As `engineer`, deploy a config change that breaks `/spells` on `test` and `prod` |
| `playground:terminate` | Delete the containers, the volumes, `runtime/` and `~/llm-praxis-demo` |
| `dev:check` | Lint the shell scripts, the YAML files and the Go code |
| `dev:test` | Run the `bats` tests and the Go tests, which need no running playground |

`playground:terminate` keeps the root CA in `~/.config/playgrounds/tls`.
