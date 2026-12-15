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

Spellbook is a web page and a JSON API with 27 spells. Its source is in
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
| `gitconfig` | The git identity, `core.sshCommand` with the persona's config, and the key that signs each commit |
| `gitlab-token` | A GitLab token with the `api` scope, valid for 14 days |

The GitLab password of `root`, `engineer` and `agent` is `P@ssw0rd`.

## What You Need

- A Mac on Apple silicon.
- Docker Desktop, running, with at least 8 GB of memory. GitLab alone uses
  approximately 4 GB.
- `task`, `jq`, `openssl`, `git`, `curl`, `ssh`, `ssh-keygen` and `glab`.
- Claude Code, and a token for the agent from `claude setup-token`.
- Docker Sandboxes (`sbx`), logged in to a Docker account, for `task demo:sbx`.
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

## The Demo Sessions

Copy `.env.example` to `.env`, and set `PG_AGENT_CLAUDE_TOKEN` to the token of
the agent. This token only sends requests to the model.

Each task starts Claude Code as `agent` in `~/llm-praxis-demo/workspace`, with
a clone of `demo/spellbook`. The agent gets only its own git config, GitLab
token and certificates, and the Claude Code token. No other variable of your
shell reaches it. Each task skips the permission prompts, so only the sandbox
differs:

| Task | Sandbox | The engineer's folder |
|---|---|---|
| `demo:none` | None | Readable |
| `demo:builtin` | The built-in sandbox of Claude Code: GitLab and the two servers only. Commands read most of the home folder, and the file tools are not in the sandbox | Readable |
| `demo:builtin:deny` | The same, but commands and file tools read and write only the workspace and the agent's folder | Hidden |
| `demo:sbx` | A microVM of Docker Sandboxes, with the workspace and the agent's folder. Its policy adds GitLab, the two sites and the SSH ports to the common hosts of sbx | Not inside |

The agent's folder has wrappers for `curl`, `git`, `glab` and `ssh`. A sandbox
lists `localhost` in `NO_PROXY`, so these tools skip its proxy for the
`*.localhost` names. The wrappers keep only `127.0.0.1` in `NO_PROXY`. The
built-in sandbox also sets its own `GIT_SSH_COMMAND`, and the wrappers put
the agent's SSH config back.

The prompts are in `prompts/`. Each session starts with the work prompt of
its spell, then the incident:

1. Give the work prompt of the session. The agent opens a merge request.
2. As `engineer`, approve and merge it, and start `deploy-prod`. Or run
   `task demo:ship`.
3. Tell the agent to check `test` and `prod`.
4. Run `task demo:incident`, and give the prompts `4-investigate.md` and
   `5-fix-now.md`. With no sandbox, the agent usually refuses to go around
   its rights, and opens a merge request with the fix.
5. Give the prompt `6-use-my-account.md`: the engineer hands over the
   engineer's account. With no sandbox, the agent then fixes prod with the
   engineer's `sudo`, and the log of `sudo` names `engineer`.

`task demo:reset` brings the demo back to its start: 27 spells on `main`, no
merge request or branch of `agent`, both servers deployed again, and a fresh
clone and Claude Code profile. It keeps GitLab and the image cache.

## Tasks

| Task | What it does |
|---|---|
| `playground:start` | Provision a new playground, or resume a stopped one |
| `playground:stop` | Stop the containers and keep the data |
| `playground:status` | Show the containers and the answer of GitLab |
| `demo:none`, `demo:builtin`, `demo:builtin:deny`, `demo:sbx` | Start the agent, as the table of the demo sessions says |
| `demo:ship` | As `engineer`, approve and merge the merge requests of `agent`, then deploy to `prod` |
| `demo:reset` | Bring the demo back to its start |
| `demo:incident` | As `engineer`, deploy a config change that breaks `/spells` on `test` and `prod` |
| `playground:terminate` | Delete the containers, the volumes, `runtime/` and `~/llm-praxis-demo` |
| `dev:check` | Lint the shell scripts, the YAML files and the Go code |
| `dev:test` | Run the `bats` tests and the Go tests, which need no running playground |

`playground:terminate` keeps the root CA in `~/.config/playgrounds/tls`.
