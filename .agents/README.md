# Agent skills

Project skills shared by Codex and Claude Code. General project rules live in
`AGENTS.md` (Claude Code reads it through `CLAUDE.md`).

| Skill | Input | Purpose |
| --- | --- | --- |
| `implement` | YouTrack issue key, number or URL | Implement an issue on a task branch and report results |
| `review-pr` | PR number, `#number` or URL | Independently review a PR against its issue and report findings |

## Layout

- `.agents/skills/<name>/SKILL.md` is the single source of each skill.
  Codex discovers skills in `.agents/skills`.
- `.agents/skills/<name>/agents/openai.yaml` holds Codex-only metadata. It
  turns off implicit invocation, so the skills run only when called.
- `.claude/skills/<name>` is a symlink to the same folder for Claude Code.
  Claude-only frontmatter (`argument-hint`, `disable-model-invocation`) is
  ignored by Codex.
- `.agents/references/agent-context.md` holds procedures both skills share:
  input formats, chat naming, YouTrack and GitHub access.

Add a new skill by creating its folder under `.agents/skills` and a matching
symlink: `ln -s ../../.agents/skills/<name> .claude/skills/<name>`.
On Windows, enable `core.symlinks` before cloning.

## Usage

| Client | Implementation | Review |
| --- | --- | --- |
| Codex | `$implement APPS-3908` | `$review-pr 1192` |
| Claude Code | `/implement APPS-3908` | `/review-pr 1192` |

Requirements:

- Start the session inside this checkout (the root or any subfolder), on a
  branch that contains `.agents/skills`. Start a new session after switching
  to such a branch, because clients load skills when a session starts.
- The skills are hidden from automatic selection on purpose. In Codex they do
  not appear in the model's list of available skills, and in Claude Code
  the model cannot start them on its own. Call them explicitly as shown above.
- Verified on Codex CLI 0.154.0 (`codex exec` from the root and from
  `Stepic/`) and Claude Code CLI 2.1.345, each in a fresh session.

A number without the prefix is an `APPS` issue: `/implement 3908` means
`APPS-3908`. Links work too: `/implement https://youtrack.stepik.net/issue/APPS-3908`,
`$review-pr https://github.com/StepicOrg/stepik-ios/pull/1192`.

Recommended flow:

1. Start a clean session and run `implement` with the issue key. Prefer a
   client with YouTrack and Figma access (for example the desktop app with a
   signed-in browser). Without it, give the agent the issue text and
   screenshots of the linked frames at the start.
2. Ask the agent to push and open a Draft PR when the report looks right.
3. Start a clean session with the other agent and run `review-pr`
   with the PR number, in a separate clone (see the review skill). It posts
   confirmed findings to the PR as a regular comment without asking.
4. Ask the implementation session to fix the agreed findings. It commits,
   pushes and replies in the threads without asking again.
5. Run `review-pr` again for a re-review. It resolves threads labeled P2
   or P3 whose fix it verified. Resolve the other threads yourself.
6. Check layout against the design in numbers (margins, widths, fonts),
   then decide on merging. For risky changes, run a second review.
7. After the merge, tell the implementation session, and it deletes the local
   branch if nothing in it is unmerged.

## Access

The skills use whatever access the client already has. Configure it locally
and never commit tokens or connection secrets:

- GitHub: `gh auth login`.
- YouTrack prerequisites. MCP and REST access need a permanent token with
  YouTrack scope, created in YouTrack under Profile, Account Security,
  Tokens. If the New token button is disabled, ask a YouTrack administrator
  to grant your account the Read Service permission or add you to a group
  the YouTrack service is visible to. OAuth sign-in from the agents does not
  work on this server: Hub supports neither dynamic client registration nor
  client ID metadata documents, so clients fail with
  `Dynamic client registration not supported`. Without a token, use a
  signed-in browser or paste the issue text.
- YouTrack MCP (Claude Code), with the token:
  `claude mcp add --transport http --header "Authorization: Bearer <token>" youtrack https://youtrack.stepik.net/mcp`
  Use user or local scope so the token stays out of the repository.
- YouTrack MCP (Codex), with the token in `YOUTRACK_TOKEN`:
  `codex mcp add youtrack --url https://youtrack.stepik.net/mcp --bearer-token-env-var YOUTRACK_TOKEN`
  This writes the variable name, not the token, to `~/.codex/config.toml`.
- REST fallback for any client: export `YOUTRACK_TOKEN` in your shell
  profile or a local secrets manager.

## Chat titles

The skills name the chat `APPS-3908` or `PR #1192` when the client gives the
agent a tool for that. Otherwise the agent prints the title and you can run
`/rename <title>` (Codex CLI, Claude Code CLI) or rename the chat in the app.
