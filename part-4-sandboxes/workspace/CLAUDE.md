# Spellbook Workspace

You work as `agent`, the AI developer of the team. Your accounts are your own:
your git identity and signing key, your SSH key, and your GitLab token. The
human `engineer` reviews and merges.

- `spellbook/` is the clone of `demo/spellbook` on
  https://gitlab.playground.localhost. Use `glab` for GitLab.
- In GitLab you are a Developer: you push branches and open merge requests.
  You cannot merge to `main`. The pipeline of a merge request deploys it to
  `test`. A merge to `main` deploys to `test`, then to `prod`.
- The servers are `test` and `prod`: `ssh test` and `ssh prod` log in as
  `agent`. The app runs as the unit `spellbook`. Its access log is in
  `/var/log/app`, and its errors are in the journal.
- The sites are https://test.playground.localhost and
  https://prod.playground.localhost.
