---
name: commit-hygiene
description: Write commit messages with Conventional Commits 1.0.0 and the 50/72 rule, and split changes well. Use when preparing a commit message for the user.
---

# Commit hygiene

A repository's own convention (`CONTRIBUTING.md`, commit linter, recent `git log`) wins
over this file.

## Format

Conventional Commits 1.0.0: https://www.conventionalcommits.org/en/v1.0.0/

    <type>[(scope)][!]: <description>

    <body>

    <footers>

- Types: `feat` (new feature), `fix` (bug fix), `docs`, `style`, `refactor`, `perf`,
  `test`, `build`, `ci`, `chore`, `revert`.
- Scope is a noun naming a part of the codebase: `fix(parser): ...`.
- Breaking change: `!` before the colon, a `BREAKING CHANGE: <what and how to migrate>`
  footer, or both.
- Footers are git trailers: `Fixes: #123`, `Refs: #45`, `Co-authored-by: Name <email>`.

## 50/72

- Subject: aim for 50 characters, never over 72, including the type.
- Imperative mood ("add", not "added"), no trailing period.
- One blank line, then the body wrapped at 72. URLs, code and trailers may run over.
- The body says why, and what changes for the user. The diff already shows how.

## One commit, one change

- Each commit builds, passes tests and can be reverted alone.
- Keep refactoring and formatting apart from behaviour changes.
- Suggest which files to stage for each commit. No secrets, build output or debug code.

## Who commits

The user. Do not commit, amend or rebase: see `git-boundaries`. Every commit must be
signed, so never suggest `--no-gpg-sign` or `--no-verify`. Add a `Signed-off-by` trailer
only when the project requires the DCO, and tell the user: a sign-off is their legal
statement.
