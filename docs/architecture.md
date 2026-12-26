# Architecture

A Linux dev box for running coding agents on macOS 26. It is one Apple `container`
(a lightweight VM) that holds herdr, omp and your tools. Your Touch ID key stays on the Mac.

> Status: not yet run end to end on real hardware. The herdr plugin was exercised in
> herdr 0.9.5 on macOS with a stand-in for omp. The image build, SSH forwarding,
> Touch ID signing from the box and the `gh` logins are untested.

## Overview

```mermaid
flowchart LR
  subgraph mac["Mac"]
    just["justfile"]
    agent["ssh-agent + Secure Enclave key"]
    git["~/dev/git"]
    repo["this repo: container/"]
  end
  subgraph box["devbox VM (user dev)"]
    herdr["herdr server"]
    omp["omp agent"]
    plugin["devbox herdr plugin"]
    home["/home/dev (volume devbox-home)"]
  end
  just -- "container CLI" --> box
  agent -- "forwarded socket" --> box
  git -- "read-write, /work/git" --> box
  repo -- "read-only, /devbox" --> box
  herdr --> omp
  herdr --> plugin
  plugin -- "review, fix" --> omp
  box -- "network, unrestricted" --> net["GitHub, model provider"]
```

## Files

| Path | Role |
|---|---|
| `justfile` | Mac commands: create, open, upgrade, stop |
| `Containerfile` | Ubuntu 26.04 image with build tools, `gh`, `fzf`, `delta` and the `dev` user |
| `container/setup.sh` | Runs inside the box: installs herdr and omp, logs in to GitHub, configures git |
| `container/justfile` | Box commands, linked to `/justfile` so `just` finds them |
| `container/herdr-config.toml` | herdr settings and keys |
| `container/herdr-plugin/` | Review panel, diff, review, findings, new worktree |
| `container/skills/` | omp skills, linked to `~/.omp/agent/skills` |
| `container/rules.md` | Short rules omp always sees, linked to `~/.omp/agent/RULES.md` |
| `container/git-hooks/` | Git hooks for every repo: block unverified pushes, then run the repo's own hook |
| `.github/workflows/lint.yml` | CI: ShellCheck on the shell scripts, for pull requests and `main` |

`container/` is mounted read-only at `/devbox`, and `setup` refuses to run from a checkout
under `~/dev/git`, so the box cannot change its own setup scripts.

## Storage

| Data | Lives in | Survives `upgrade` and `destroy` |
|---|---|---|
| Repos (`repos/`) and worktrees (`worktrees/<repo>-wt/<branch>`) | Mac `~/dev/git`, at `/work/git` | Yes |
| omp sessions and login, `gh` token, git config, herdr layout | Volume `devbox-home` | Yes |
| Review findings | The worktree's git directory, `devbox-findings.json` | Yes |
| Running processes, other changes to the system | The container | No |

`setup` copies `herdr-config.toml` over `~/.config/herdr/config.toml`, so make herdr
changes in this repo.

## Keys and GitHub

- The private key is a Secure Enclave `sk-ecdsa` key held by macOS. `just` loads it into
  the Mac's `ssh-agent` if needed, and `container --ssh` forwards that agent.
- The forwarded socket is owned by root after every start. `_start` hands it to `dev`.
- git signs commits with the key and pushes over SSH. Each signature asks for Touch ID.
- `gh` logs in inside the box. It supplies your name and email, and uploads the public key
  if GitHub lacks it, with a temporary admin permission that setup then removes.

## Skills and commit signing

| Skill | Covers |
|---|---|
| `code-standards` | Short names, few comments, project conventions first |
| `testing` | Tests that fail without the change |
| `git-boundaries` | The agent commits and pushes when asked, only signed with Touch ID |
| `commit-hygiene` | Conventional Commits 1.0.0, 50/72 |
| `pull-request` | Title and a short, plain description, no test steps |
| `code-review` | What to check and how to report; also drives the review button |

The user commits and pushes, or asks the agent to; each signature and push still needs
the user's Touch ID. Commits and tags carry SSH
signatures from the Touch ID key, which GitHub shows as Verified. They are not OpenPGP
(GPG) signatures. The `pre-push` hook refuses new commits that do not verify against
`~/.ssh/allowed_signers`. The image sets `core.hooksPath` through `GIT_CONFIG_*`, which
outranks a repository's own setting (Husky's, for one); the hook then runs the repository's
client hooks from wherever that setting points.

None of this is enforced against a hostile agent: it can skip local hooks, and GitHub
signs commits made through its API with the `gh` token, so "Require signed commits" does
not stop them. Options still open: log `gh` out after setup, or filter the forwarded agent
so the box can sign but not log in.

## Lifecycle

| Command | What happens |
|---|---|
| `just setup` | Creates `~/dev/git`, builds the image, creates the volume and container if missing, runs `setup.sh` |
| `just herdr` | Starts the box if needed, then attaches to herdr |
| `just refresh` | Checks the key, rebuilds with cache, stops herdr, replaces the container, runs `setup`. No `git pull` |
| `just upgrade` | `git pull`, checks the key, rebuilds without cache, stops herdr, replaces the container, runs `setup` |
| `just add-repo <url>`, `just remove-repo <name>` | Clones or trashes a repo inside the box and syncs herdr workspaces |
| `just sync-repos` | Opens missing workspaces and closes ones whose folders are all gone |
| `just down` | Stops the container |
| `just destroy` | Deletes the container and keeps the data |

## herdr plugin

herdr plugins cannot draw native buttons, so `ui.sh` shows clickable `fzf` screens and
draws the tabs and actions in their headers.

1. Creating or focusing a Git workspace adds the **review panel** to the right of its first
   pane; `just panel` or `shift+a` adds one to any other tab. After a server restart the plugin
   replaces the restored, empty panels with one per workspace.
2. The tabs stay on top; **Diff**, **Findings** and **PR** swap the view below
   them in the same pane. Diff shows every uncommitted change, including new files, with
   comments under their lines, and reloads when
   the tree changes. **Approve** there asks the agent to commit and push those files, and
   refuses if they changed since they were shown. A comment lasts as long as that version of
   its file. **Reject** sends it your comments, kept in
   the git directory until then.
3. **Run Review** sends everything changed since the branch left the default branch,
   committed or not, to `omp -p` with only `read`, `grep` and `glob`, and URL fetching off.
   The result must match `schema.json`. It runs in the background, one per worktree.
4. Under Findings, **Work on findings** sends the ticked ones to the tab's agent, or the
   workspace's only one, and they leave the list. **Reject** and **Clear all** drop findings
   without sending anything.
5. **PR** has a second read-only `omp -p` write the title and description of the branch's
   commits. **Approve** pushes the branch and runs `gh pr create --draft` with that text,
   unless the branch or its HEAD changed since. **Reject** has the text rewritten.
6. **Worktree** passes an explicit path, because herdr's own layout cannot produce
   `<repo>-wt`.

Nothing in the panel blocks a commit or a push made outside it.

## Security boundaries

The VM protects the rest of your Mac. These are the ways through it:

- **Shared folder.** The box can write `~/dev/git`, including git hooks and config. Running
  git or repo scripts there on the Mac can run code the box planted.
- **SSH agent.** The box can ask to sign with any key in your Mac's agent. Only Touch ID
  keys prompt. Deny prompts you did not cause.
- **GitHub token.** The agent can read the `gh` token. With `repo` access it can change
  your repositories and their protection rules without Touch ID.
- **Upgrade.** `just upgrade` runs what it pulls from this repository on the Mac, and that
  token can push here. Read incoming changes before upgrading.
- **Network.** Outbound traffic is not filtered. NVIDIA OpenShell was considered for this
  and is not included.

Worktrees record `/work/git/...` paths, so git does not work in them from the Mac.
