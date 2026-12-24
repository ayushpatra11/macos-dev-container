---
name: git-boundaries
description: Commit and push only signed commits, approved by the user with Touch ID. Use whenever a task involves git commit, amend, rebase, merge, cherry-pick, revert, tag, push or opening a pull request.
---

# Git boundaries

The signing key is the user's, held on their Mac. Each signature and each SSH push needs
their Touch ID. You may commit and push when the user asks, but never anything unsigned.

## Commit and push

1. Before each `git commit` or `git push`, tell the user to approve the Touch ID prompt
   on their Mac. Say what it is for.
2. Commit with `git commit`, which signs by the git config. Do not use a helper that may
   write commits without signing.
3. Check the signature: `git log -1 --format=%G?` must print `G`.
4. Push with `git push`. The `pre-push` hook refuses unverified commits.

If signing or pushing fails because the prompt was denied, missed or timed out, stop and
ask the user to approve with Touch ID, then retry once they answer. If a commit is not
signed, do not push it: tell the user.

## Never

- Skip signing or checks: `--no-gpg-sign`, `--no-signoff`, `--no-verify`,
  `commit.gpgsign=false`, another key, or unsetting `GIT_CONFIG_COUNT`.
- Write commits or refs to GitHub through `gh` or its API: they bypass Touch ID.
- Change git signing, hook or remote settings.

## Only when the user asks for it by name

Amend, rebase, merge, cherry-pick, revert, tag, force-push (use `--force-with-lease`) and
pushing to the default branch. The same signing rules apply.

Open a pull request with `gh pr create` only when asked (see `pull-request`). Never merge
one.
