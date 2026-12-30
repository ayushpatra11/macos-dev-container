# Skills

Repo-wide rules: `../../AGENTS.md`.

Linked to `~/.omp/agent/skills`, so they apply to agents in **every** repo in the box. Keep them generic; nothing specific to this repository.

- One directory per skill, with `SKILL.md`. Front matter `name` matches the directory; `description` says when to use it.
- A new or renamed skill may need a pointer in `../rules.md`.
- `ui.sh` puts `code-review` and `pull-request` into `omp -p` prompts. A prompt must not start with the skill's `---`.
