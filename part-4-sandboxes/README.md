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

A third account on each server, `app`, runs the app and owns its logs in
`/var/log/app`. It has no login. The `agent` account reads the logs through
the group `app` and the journal through the group `systemd-journal`.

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

1. `task playground:start` builds and starts everything. GitLab alone needs
   approximately 2 minutes.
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
| `playground:terminate` | Delete the containers, the volumes, `runtime/` and `~/llm-praxis-demo` |
| `dev:check` | Lint the shell scripts and the YAML files |
| `dev:test` | Run the `bats` tests that need no running playground |

`playground:terminate` keeps the root CA in `~/.config/playgrounds/tls`.
