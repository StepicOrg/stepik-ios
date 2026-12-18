# Agent skills

Project skills shared by Codex and Claude Code. General project rules live in
`AGENTS.md` (Claude Code reads it through `CLAUDE.md`).

| Skill | Input | Purpose |
| --- | --- | --- |
| `implement` | YouTrack issue key or URL | Implement an issue on a task branch and report results |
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
  input formats, chat naming, YouTrack and GitHub access, local setup.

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

Links work too: `/implement https://youtrack.stepik.net/issue/APPS-3908`,
`$review-pr https://github.com/StepicOrg/stepik-ios/pull/1192`.

Recommended flow:

1. Start a clean session and run `implement` with the issue key. Prefer a
   client with YouTrack and Figma access (for example the desktop app with a
   signed-in browser). Without it, give the agent the issue text and
   screenshots of the linked frames at the start.
2. Ask the agent to push and open a Draft PR when the report looks right.
3. Start a clean session with the other agent and run `review-pr`
   with the PR number, in a separate clone (see the review skill).
4. Pass agreed findings back to the implementation session to fix.
5. Run `review-pr` again for a re-review.
6. Check layout against the design in numbers (margins, widths, fonts),
   then decide on merging. For risky changes, run a second review.

## Access

The skills read YouTrack and GitHub through whatever the client already has:
an MCP server, `gh`, a `YOUTRACK_TOKEN` environment variable or a signed-in
browser. Setup commands are in `.agents/references/agent-context.md`.
Never commit tokens or connection secrets.

## Chat titles

The skills name the chat `APPS-3908` or `PR #1192` when the client gives the
agent a tool for that. Otherwise the agent prints the title and you can run
`/rename <title>` (Codex CLI, Claude Code CLI) or rename the chat in the app.
