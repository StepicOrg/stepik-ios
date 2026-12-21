---
name: implement
description: Implement a Stepik iOS YouTrack issue end to end from its key, number or URL. Use only when the developer explicitly invokes it with an issue key, number or link.
argument-hint: "<APPS-1234 | 1234 | https://youtrack.stepik.net/issue/APPS-1234>"
disable-model-invocation: true
---

# iOS implementation

Implement one YouTrack issue and hand back a verifiable report. `AGENTS.md`
holds the project rules, this skill adds only the workflow. Before step 1 read
`.agents/references/agent-context.md`: input formats, chat naming, access.

Input: `$ARGUMENTS`

If the line above still shows a literal placeholder, take the input from the
developer message that invoked the skill.

## Boundaries

- Ask before changing dependencies, deployment targets, signing or
  the persisted data schema.
- Push and open a PR, always as a draft, only when the developer asked for it
  in this session.
- If the working tree is dirty in files the task must touch, stop and ask.

## 1. Initialize

1. Validate the issue key and name the chat.
2. Fetch the issue. Without its text do not continue.
3. Work out the goal, acceptance criteria, scope, constraints and blockers. If
   the issue is resolved, or blocked by an unresolved one, say so and ask
   whether to proceed.
4. Check the repository state and look for branches with the whole key
   (`APPS-392` must not match `APPS-3925`):

   ```sh
   KEY_RE="(^|[^[:alnum:]])<issue-key>([^[:digit:]]|\$)"
   git for-each-ref --format='%(refname:short)' refs/heads | grep -iE "$KEY_RE"
   git ls-remote --heads origin | grep -iE "$KEY_RE"
   ```

5. Reuse a branch without asking only when its name is exactly the `AGENTS.md`
   form for the current git author. If other branches carry the key (with
   a suffix, another author or type), list them and ask before reusing any.
   Otherwise create one from an up-to-date `origin/dev`, or `origin/master` for
   a production hotfix. Take the initial and surname from earlier branches
   of the same author. If that is unclear, ask once:

   ```sh
   git for-each-ref --format='%(refname:short) %(authorname)' refs/heads refs/remotes | grep -F "$(git config user.name)"
   ```

   If the reused branch is ahead of its base, compare its commits with
   the acceptance criteria and plan only the remaining work.
6. State your assumptions and keep going.

## 2. Implement

1. Explore the current implementation, callers, tests, localization and
   analytics. List affected components and risks before editing.
2. For a bug, keep this order:
   1. Measure the actual values (frames, insets, state, timing) that show it.
   2. Write a test that fails on the old code. For a UI bug, repeat the app's
      screen hierarchy in it (window, tab bar, navigation, the screen).
   3. Change the code.

   Skip the test only if it needs a refactoring beyond the task, or the behavior
   is out of reach of tests (for example system UI). Report the obstacle, what
   you checked instead and the remaining risk. If a test can be written but not
   run here, write it and report why it was not run.
3. Make the smallest change that satisfies the acceptance criteria.
4. Run the checks below. Record exact commands and results, and the reason
   for each skipped check.
5. Review the full diff yourself: requirements, regressions, edge cases,
   concurrency, memory, API availability, localization, accessibility. Fix
   what you find, then commit.
6. When asked to fix review findings, use new commits, push and reply in
   the threads. If the branch has no PR, do not open one.
7. When the developer says the PR is merged, or asks to clean up, delete
   the local task branch with `git branch -d`, never `-D`, if both hold:
   - after `git fetch origin`,
     `git merge-base --is-ancestor <branch> origin/<base>` succeeds;
   - no worktree has it checked out (`git worktree list`). If only this
     checkout has it, first switch to the base branch and fast-forward it
     to `origin/<base>`. If Git refuses, keep the branch.

   If the branch stays, say why (after a squash merge the first condition
   always fails). Leave the remote branch alone.

### Checks

While the code is changing, use one simulator and run only the tests
the change needs. When the code is ready, run these checks once:

- App or extension code: the full `StepicTests` and a manual check.
- `StepikModel` only: `swift test --package-path StepikModel`. If the API or
  values the app uses change, add the full `StepicTests` and a manual check of
  the screens that use them.
- Only tests: the changed suites.
- Docs, CI, scripts: checks that fit the change.

Add `StepicUITests` if the change affects a journey they cover. If these
checks or a review lead to another code change, repeat only the affected
tests and states.

Manual check:

- Cover the minimum supported iOS, the latest, and the one where the behavior
  changed, if any. If a runtime is missing, use the closest one and report it.
- A state is a screen with its visible data, orientation and the layout settings
  that matter. For changed UI include those from `AGENTS.md`, section
  Localization and accessibility. Take at most one screenshot per state and iOS
  version. Only a code change that affects the state allows another.
- Read coordinates and texts from the accessibility tree, not from screenshots.

Stop, describe what is known and what you tried, and ask the developer how
to proceed after either:

- Two failed fixes of the same defect: code changes meant to remove it, after
  which a check still shows it. Count all hypotheses about one defect together.
- More than 15 screenshots in the whole task, including rebuilds, retakes and
  new defects.

## 3. Report

- Issue key, title and branch.
- Commits (`git log --oneline <base>..HEAD`), affected components and files.
- Acceptance criteria, each marked done, partial or not done, with evidence.
- Checks with exact commands and results, skipped checks with reasons.
- Known limitations and residual risks.
- PR link, or the next step: "ask me to push and open a Draft PR", then
  `review-pr <PR number>` in a clean session.
