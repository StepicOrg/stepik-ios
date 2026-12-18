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

## Experiment results (APPS-3925)

Both skills were tried on APPS-3926 (a new `product_kind` field and a
placeholder for showcase courses) in December 2026, with Codex
(`gpt-6-astra`) and Claude Code. Each run used a fresh session and a
separate clone.

| Check | Result |
| --- | --- |
| Invalid key or URL, missing PR | Both agents stopped and listed accepted formats |
| No YouTrack access | Both agents tried the sources in order and asked for the issue text |
| Uncommitted user work | Kept intact by both agents |
| Seeded PR with 4 known defects | Claude Code found 3, Codex found 2; neither checked the UI requirement without the issue text; 0 false positives |
| Exp 1: Codex implements, Claude Code reviews | Codex fixed the seeded defects, added model v96 and the placeholder, 3 developer interventions. Claude Code (desktop, own YouTrack and Figma access) ran the app on a simulator and found 2 runtime P2 issues |
| Exp 2: Claude Code implements, Codex reviews | Codex found a P1 (paid showcase fails to load in the IAP flow) in one run and the card width P1 only in another run, after a design screenshot |

Findings:

- Access matters more than the choice of agent. Without the issue and the
  design, neither agent can verify UI requirements.
- Results vary between runs of the same agent. One review pass is not
  enough for risky changes.
- Visual comparison misses small layout errors: a card 30 pt wider than the
  design passed one review that compared screens by eye.
- Both implementers reused a branch that only contained the issue key, so
  branch reuse now asks first.
- `git worktree` checkouts fail with git-crypt here; the review skill uses a
  local clone unlocked with the existing key.
- Codex in `workspace-write` cannot write to `.git` and cannot open the
  browser; reviews that build or fetch need broader access.
- Local builds with Xcode 27 need `IPHONEOS_DEPLOYMENT_TARGET=15.0` on the
  command line (project files stay unchanged). Quick specs are not
  discovered there, so agents must report them as not run.

Not covered: a full re-review cycle after fixes, iOS 12 to 14, and iPad.

## Access

The skills read YouTrack and GitHub through whatever the client already has:
an MCP server, `gh`, a `YOUTRACK_TOKEN` environment variable or a signed-in
browser. Setup commands are in `.agents/references/agent-context.md`.
Never commit tokens or connection secrets.

## Chat titles

The skills name the chat `APPS-3908` or `PR #1192` when the client gives the
agent a tool for that. Otherwise the agent prints the title and you can run
`/rename <title>` (Codex CLI, Claude Code CLI) or rename the chat in the app.
