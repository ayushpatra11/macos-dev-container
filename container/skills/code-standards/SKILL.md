---
name: code-standards
description: Write code to open source standards, with short names and few comments. Use whenever writing or changing code in any language.
---

# Code standards

## The project comes first

Read `CONTRIBUTING.md`, `AGENTS.md`, linter and formatter settings, and the neighbouring
files. Match them, even where this file differs.

## Scope

- Make the smallest change that solves the problem. No unrequested features, abstractions
  or drive-by rewrites.
- Reuse what the codebase and standard library offer before adding a dependency. A new
  dependency needs a compatible licence, active upkeep and the user's approval.
- Keep licence headers. Do not copy code whose licence does not allow it.

## Names

- Short and clear: the smaller the scope, the shorter the name. `i`, `err`, `ctx`, `cfg`
  are fine locally; exported names say more.
- Do not repeat the context: `user.name`, not `user.userName`; `http.Server`, not
  `http.HTTPServer`.
- Avoid filler such as `data`, `info`, `helper`, `manager`, `tempValueForProcessing`.

## Comments

- Default to none. Make the code clear instead.
- Comment only what the code cannot say: why, a constraint, a workaround with a link.
- Never narrate the code, record history, leave commented-out code or mention the task or
  conversation.
- Keep the doc comments the language or project expects on public APIs, in one or two
  lines.

## Structure and errors

- Small functions with one job; early returns over deep nesting.
- Handle or return every error, with context. Never swallow one.
- Validate input at trust boundaries. No secrets in code or logs.

## Language baselines

| Language | Follow | Run |
|---|---|---|
| Go | Effective Go, Go Code Review Comments | `gofmt`, `go vet`, `golangci-lint` |
| Python | PEP 8, PEP 257 | `ruff format`, `ruff check` |
| Shell | Google Shell Style Guide, `set -euo pipefail` | `shellcheck` |
| Rust | Rust API Guidelines | `cargo fmt`, `cargo clippy` |
| C (kernel) | Linux kernel coding style | `checkpatch.pl` |

Run the project's formatter, linter and tests before calling work done. If a tool is
missing, say so.
