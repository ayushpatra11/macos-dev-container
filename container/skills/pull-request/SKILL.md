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

Wrap prose at 72 columns, because it often becomes the commit body. URLs, tables, code
blocks and checklists may run over. Without a template, use:

    ## Description

    The problem and why it matters.

    ## Solution

    What changed, and the choices a reviewer should question.

    ## Testing

    The commands run and their results.

    ## Issue

    Fixes: #123

Add `## Backport` when the project keeps release branches.

## Rules

- Write for a reader who has not seen the conversation. Keep it short.
- Claim only what was run. State what is untested.
- Call out breaking changes, migrations and security impact.
- Keep one topic per pull request; split large ones.
- Before handing over: run tests and linters, and review your own diff with the
  `code-review` skill.
- Push and open the pull request only when asked (see `git-boundaries`); otherwise give the
  user the title and the description. Never merge.
- Never sign a CLA or tick a checklist item for the user.
