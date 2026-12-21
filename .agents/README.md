# Agent skills

Skills shared by Codex and Claude Code. Project rules live in `AGENTS.md`,
which Claude Code reads through `CLAUDE.md`.

| Purpose | Codex | Claude Code |
| --- | --- | --- |
| Implement a YouTrack issue | `$implement APPS-3908` | `/implement APPS-3908` |
| Review a PR against its issue | `$review-pr 1192` | `/review-pr 1192` |

Links work too, and `implement` accepts a bare issue number. Start a new session
inside this checkout, on a branch with `.agents/skills`: clients load skills
when a session starts. The skills run only when called explicitly.

## Layout

- `.agents/skills/<name>/SKILL.md` is the single source of each skill.
  `agents/openai.yaml` next to it holds Codex-only metadata.
- `.claude/skills/<name>` is a symlink for Claude Code. Create it with
  `ln -s ../../.agents/skills/<name> .claude/skills/<name>`. On Windows, enable
  `core.symlinks` before cloning.
- `.agents/references/` holds procedures and commands read on demand.

Keep each rule in one place and link to it from the others.

## Recommended flow

1. Run `implement` in a clean session, preferably in a client with YouTrack and
   Figma access. Otherwise provide the issue text and design screenshots.
2. When the report looks right, ask it to push and open a Draft PR.
3. Run `review-pr` in a clean session of the other agent, in a separate clone.
4. Ask the implementation session to fix the agreed findings, then run
   `review-pr` again. Resolve the threads it leaves open.
5. Check layout against the design in numbers (margins, widths, fonts) and
   decide on merging. For risky changes, run a second review.
6. After the merge, tell the implementation session to clean up its branch.

## Access

Configure access locally and never commit tokens or connection secrets:

- GitHub: `gh auth login`.
- YouTrack MCP and REST need a permanent token with YouTrack scope from Profile,
  Account Security, Tokens. If New token is disabled, ask an administrator for
  the Read Service permission or a group the YouTrack service is visible to.
  OAuth sign-in does not work on this server
  (`Dynamic client registration not supported`).
  Without a token, use a signed-in browser or paste the issue text.
- YouTrack MCP (Claude Code), with the token:
  `claude mcp add --transport http --header "Authorization: Bearer <token>" youtrack https://youtrack.stepik.net/mcp`
  Use user or local scope to keep the token out of the repository.
- YouTrack MCP (Codex), with the token in `YOUTRACK_TOKEN`:
  `codex mcp add youtrack --url https://youtrack.stepik.net/mcp --bearer-token-env-var YOUTRACK_TOKEN`
- REST fallback: export `YOUTRACK_TOKEN` from your shell profile or a local
  secrets manager.
