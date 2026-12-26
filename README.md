# macos-dev-container

A Linux dev box on macOS 26 using Apple's `container`, with a Touch ID SSH key held in the Mac's Secure Enclave.

Run `just help` for every command. How it fits together: [docs/architecture.md](docs/architecture.md).

## Setup

Once, by hand:

1. Install the tools. `container` needs Rosetta to build images:

       brew install container just
       softwareupdate --install-rosetta --agree-to-license

2. Create a Touch ID SSH key and load it into macOS's SSH agent. Press Enter if asked for a
   PIN. Skip the first command if you already have a key.

       sc_auth create-ctk-identity -l ssh -k p-256-ne -t bio
       /usr/bin/ssh-add -K -S /usr/lib/ssh-keychain.dylib

   The private key stays in the Secure Enclave. The recipes reload it after a reboot.

3. Copy the public key:

       /usr/bin/ssh-add -L | grep '^sk-' | pbcopy

   Add it twice at <https://github.com/settings/ssh/new>: once with key type
   **Authentication Key** and once with **Signing Key**.

Then, from this folder, which must be outside `~/dev/git` because the box can write there:

    just setup

On the first run omp's setup wizard opens; type `/exit` when done.

This creates `~/dev/git`, builds the image, creates the container, and installs and
configures herdr and omp. Inside the box it logs in with `gh` (open the printed URL on
your Mac) and sets your git name and email from your GitHub account. It is safe to re-run.

If GitHub lacks your key for authentication or signing, setup adds it, which takes two
extra approvals: one to grant the permission and one to remove it.

## Daily use

`just herdr` starts the box if needed and opens the session.

`just refresh` replaces the container and reruns setup, keeping repos, sessions, logins
and herdr layout. Running processes stop. Pass the same `mem=` and `key=` you gave `setup`.

The push guard sets `core.hooksPath`, so `pre-commit install` refuses. Run
`env -u GIT_CONFIG_COUNT pre-commit install` in the box instead.

Inside a herdr pane: `just add <url>`, `just wt <repo> <branch>`, `just wt-ls`,
`just wt-rm <repo> <branch>`, `just wt-clean <repo>`, `just remove <repo>`, `just panel`. In a repo with
its own justfile, use `just -f /devbox/justfile <command>`. The Mac commands refuse to run inside
the box.

`just wt-clean <repo>` fetches the repo, then removes its worktrees whose branch is merged into
the default branch, including squash and rebase merges of GitHub pull requests. It keeps the
branches, and keeps any worktree that has uncommitted changes or that you run it from. Ignored
files in a removed worktree are deleted.

Also: `just down` stops the box, `just check` tests SSH and access. To change memory or
the image: `just destroy`, then `just mem=6G setup`.

## Repos

From the Mac: `just add-repo <url>` (HTTPS or SSH) and `just remove-repo <name>`. Removing
moves the repo to `~/dev/git/.trash` and refuses while it has worktrees. After deleting or
copying repos by hand, run `just sync-repos`. A workspace closes once none of its panes is in
an existing folder.

## Review panel in herdr

Each Git workspace starts with one panel on the right. `just panel` or `shift+a` adds one to
whichever tab you are on, for that pane's repo or worktree. The tabs stay on top and the
view below them changes in place.

| Button | Keys (after `ctrl+b`) | Shows |
|---|---|---|
| Diff | `shift+v` | All uncommitted changes on one page, with line numbers, updated as the agent edits |
| Findings | `shift+f` | The last review's findings |
| PR | `shift+u` | A pull request title and description written by omp for the branch's commits |
| Worktree | `shift+g` | A popup to create `~/dev/git/worktrees/<repo>-wt/<branch>` |
| Run Review | `shift+c` | No new view: omp reviews all changes since the default branch in the background. Green when idle, red while running |

The keys act on the current tab's panel, and `ctrl+b z` zooms it.

To review by hand, under Diff:

- Click a line, or press Enter on it, to comment. Enter saves and Esc cancels; the comment
  stays under its line. A file's name takes a comment on the whole file, and **Comment**
  does the same for the highlighted line.
- **Reject** sends your comments, and anything more you type, to the agent.
- A comment disappears once its file changes, is committed, or you switch branch.
- **Clear** deletes your pending comments.
- **Approve** asks the agent to commit the listed files and push the branch. It asks you to
  confirm first, and each signature and push still needs Touch ID.

Under PR:

- **Approve** pushes the branch and opens a draft pull request with exactly the text shown.
  Uncommitted files are left out; if there are any, it lists them and asks you to confirm.
- **Reject** takes your comments and has the text rewritten.

With findings:

- **Run Review** can be pressed from any tab. It asks what to review: everything since the
  default branch, uncommitted changes, this branch against a base branch, a commit, an open
  pull request, or everything with your own instructions. You can keep working while it runs.
- A finding sent to the agent leaves the list; run the review again to check the fix.
- Click a finding, or press Tab, to tick it. **Work on findings** sends only the ticked ones
  to the agent.
- **Reject** drops the findings you disagree with: the ticked ones, or else the highlighted
  one. **Clear all** drops every finding after asking.
- **Open** shows the line.

herdr's own right-click "New worktree" still uses `worktrees/<repo>/<branch>`, so use the
button or the key.

Without right-click, `ctrl+b shift+o` opens an existing worktree and `ctrl+b shift+k`
removes the current one after asking. `ctrl+b ?` lists every key.

## Upgrade

    just upgrade

Pulls this repo, rebuilds the image from scratch, replaces the container and reinstalls
herdr and omp. Pass the same `mem=` and `key=` you gave `setup`.

Kept: omp sessions, herdr layout and logins (in the `devbox-home` volume), and repos
and worktrees (in `~/dev/git`). Lost: running processes, and anything installed by hand
outside `/home/dev` and `/work/git`. Finish or pause agent work first.

## Limits

- The agent is told to commit and push only when asked, and only signed. That is a skill,
  not a block; the `pre-push` hook refuses unverified commits but can be skipped.
- `gh` keeps its token in the box, where the agent can read it. With `repo` access it can
  change your repositories, and commit to them through the API, without Touch ID.
- `just upgrade` runs what it pulls from GitHub, and that token can push there. Read the
  incoming changes first.
- Worktrees record `/work/git/...` paths, so git does not work in them from the Mac side.
- The box can write to `~/dev/git`, including git hooks and config. Running git there on
  the Mac can run code the box planted.
- Any process in the box can ask the agent to sign. Deny Touch ID prompts you did not cause.
