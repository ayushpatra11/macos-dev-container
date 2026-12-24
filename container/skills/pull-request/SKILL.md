---
name: pull-request
description: Write pull request titles and descriptions and prepare a branch for review. Use before opening or updating any pull request.
---

# Pull requests

Use the repository's pull request template if there is one (`.github/`), and fill every
section. A repository's own rules win over this file.

## Title

A Conventional Commits subject: `<type>(scope): <description>`. Aim for 50 characters,
never over 72. It often becomes the squash commit subject.

## Description

Keep it as short as it can be while a person can still follow it. Without a template,
write no headings:

    One or two plain sentences: what this changes and why.

    - The few changes a reviewer needs to know about

    Fixes: #123

- Most pull requests need under ten lines. A small one needs no list.
- Plain words, as you would tell a colleague. Do not list files or retell the diff.
- No testing section, test steps, commands or results. Add them only if the user or the
  template asks.
- Mention a risk, breaking change, migration, security impact or something important left
  untested in one sentence, and only when there is one.
- Do not hard-wrap: one line per paragraph or list item. GitHub shows every newline in a
  description as a line break. The 72-column limit is for commit messages only.

Add `## Backport` when the project keeps release branches.

## Rules

- Write for a reader who has not seen the conversation.
- Claim nothing you did not check.
- Keep one topic per pull request; split large ones.
- Before handing over: run tests and linters, and review your own diff with the
  `code-review` skill.
- Push and open the pull request only when asked (see `git-boundaries`); otherwise give the
  user the title and the description. Never merge.
- Never sign a CLA or tick a checklist item for the user.
