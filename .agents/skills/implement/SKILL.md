---
name: implement
description: Implement a Stepik iOS YouTrack issue end to end from its key, number or URL (for example APPS-3908 or 3908). Use only when the developer explicitly invokes it with an issue key, number or link.
argument-hint: "<APPS-1234 | 1234 | https://youtrack.stepik.net/issue/APPS-1234>"
disable-model-invocation: true
---

# iOS implementation

Implement one YouTrack issue in this repository and hand back a verifiable
report. Follow `AGENTS.md` for all project rules (git, build, lint,
architecture, verification); this skill adds only the task workflow.
Read `.agents/references/agent-context.md` before step 1. It defines input
formats, chat naming, and how to reach YouTrack and GitHub.

Input: `$ARGUMENTS`

If the line above still shows a literal placeholder, take the input from the
developer message that invoked the skill.

## Boundaries

- Allowed without asking: read anything in the checkout, create or switch to
  the task branch, edit files, build, test, lint, and make local commits.
- Ask first: push, open or edit a PR, change YouTrack, comment anywhere,
  change dependencies, deployment targets, signing or persisted data schema.
  A request to fix review findings already covers its push and replies.
- Draft PR only when the developer asked for it in this session.
- Preserve uncommitted work that is not yours. If the working tree is dirty
  in files the task must touch, stop and ask.

## 1. Initialize

1. Parse and validate the issue key. A bare number is an `APPS` issue:
   `1234` means `APPS-1234`. On invalid input stop and ask.
2. Name the chat with the issue key, or print the fallback line.
3. Fetch the issue with the source order from the reference. If it is not
   available, report the reason and ask for the issue text. Do not continue
   with guessed requirements.
4. Summarize for yourself: goal, acceptance criteria, state, priority,
   linked and blocking issues, relevant comments and attachments.
   If the issue is resolved, or blocked by an unresolved issue, say so and
   ask whether to proceed.
5. Define scope, out-of-scope items, constraints and possible blockers.
6. Check the repository state with the commands in `AGENTS.md`, and look
   for branches with the whole key. A substring match is not enough:
   `APPS-392` must not match `APPS-3925`.

   ```sh
   KEY_RE="(^|[^[:alnum:]])<issue-key>([^[:digit:]]|\$)"
   git for-each-ref --format='%(refname:short)' refs/heads | grep -iE "$KEY_RE"
   git ls-remote --heads origin | grep -iE "$KEY_RE"
   ```

7. Reuse a branch without asking only when its name is exactly
   `<type>/<initial-and-surname>/<issue-key>` for the current git author.
   If other branches carry the key (with a suffix, another author or another
   type), list them and ask before reusing any. Otherwise create one by the
   `AGENTS.md` naming rule from an up-to-date base (`origin/dev`, or
   `origin/master` for a production hotfix). Take the initial and surname
   from earlier branches of the same git author, for example
   `git for-each-ref --format='%(refname:short) %(authorname)' refs/heads refs/remotes | grep -F "$(git config user.name)"`.
   If that is unclear, ask once. Pick the branch type from the issue
   (feature, fix, chore, docs and so on).
   If the reused branch already has commits ahead of its base, compare them
   with the acceptance criteria first and plan only the remaining work.
8. Ask the developer only about material ambiguities. State any reasonable
   assumption you make and keep going.

## 2. Implement

1. Explore the current implementation, its callers, tests, localization and
   analytics. Verify every API and model in the checkout.
2. List affected components and risks before editing.
3. Characterize existing behavior with tests before changing shared logic.
   For a bug, keep this order:
   1. Measure the actual values (frames, insets, state, timing) that show it.
   2. Write a test that fails on the old code. For a UI bug, repeat the app's
      screen hierarchy in it (window, tab bar, navigation, the screen).
   3. Change the code.

   Skip the regression test only if it cannot be written without a refactoring
   beyond the task, or the behavior is out of reach of tests (for example
   system UI). Then report the concrete obstacle, what you checked instead
   and the remaining risk. If a test can be written but not run here, write it
   anyway and report it as not run, with the reason.
4. Make the smallest change that satisfies the acceptance criteria, in the
   local pattern of the touched module.
5. Run the checks that match the change (`AGENTS.md`, sections Project and
   build, Verification), in the order from "Checks" below. Record exact
   commands and results. When a check is skipped (for example git-crypt
   locked config or no simulator), say why.
6. Review the full diff yourself as a reviewer would: requirements,
   regressions, edge cases, concurrency, memory, API availability,
   localization, accessibility. Fix what you find.
7. Commit locally with Conventional Commits and a `Refs: <issue-key>` footer.
   Stage only task files.
8. Push and open a Draft PR only if the developer asked. Use
   `.github/pull_request_template.txt` and the PR title format from
   `AGENTS.md`, for example
   `[APPS-3926] feat(course-info): add showcase placeholder`.
9. When the developer asks you to fix review findings, fix them in new
   commits, push, and reply in the threads by the `AGENTS.md` rules, without
   asking again. If the branch has no PR, do not open one.
10. When the developer says the PR is merged, or asks to clean up, delete
    the local task branch if both conditions hold:
    - it is fully merged: after `git fetch origin`,
      `git merge-base --is-ancestor <branch> origin/<base>` succeeds;
    - no worktree has it checked out (`git worktree list`). If only this
      checkout has it, switch to the base branch first and fast-forward it
      to `origin/<base>`. If Git refuses, keep the branch.

    Use `git branch -d`, never `-D`. If the branch stays, say why. After
    a squash merge the first condition fails even though the change is in
    the base: keep the branch and name the squash merge as the reason.
    Leave the remote branch alone.

### Checks

While the code is changing, use one simulator and run only the tests
the change needs. When the code is ready, run these checks once:

| What changed | Tests | Manual check |
| --- | --- | --- |
| `StepikModel` only, and the app sees the same API and values | `swift test --package-path StepikModel` | No |
| `StepikModel`, and the API or values the app uses change | the same, plus the full `StepicTests` | Yes, of the screens that use them |
| App or extension code | the full `StepicTests` | Yes |
| Only tests | the changed suites | No |
| Docs, CI, scripts | checks that fit the change | No |

Add `StepicUITests` if the change affects a journey they cover. If these
checks or a review lead to another code change, repeat only the affected
tests and states.

Manual check:

- Cover the minimum supported iOS, the latest iOS, and the version where
  the behavior changed, if there is one. If a runtime is not installed, use
  the closest one and report it.
- A state is a screen with its visible data state, orientation and the layout
  settings that matter for the task (text size, appearance, window size).
  For changed UI these include the ones listed in `AGENTS.md`, section
  Localization and accessibility.
  Take at most one screenshot per state and iOS version. A rebuild alone does
  not allow another one. A code change that affects the state does.
- Read coordinates and texts from the accessibility tree, not from screenshots.

Stop, describe what is known and what you tried, and ask the developer how
to proceed when either limit is reached:

- Two failed fixes of the same defect. A failed fix is a code change meant
  to remove the defect, after which a check still shows it. Count all
  hypotheses about one defect together, and different defects separately.
- More than 15 screenshots in the whole task. Rebuilds, retakes and new
  defects do not reset this count.

## 3. Report

Report:

- Issue key, title and branch.
- Commits (`git log --oneline <base>..HEAD`).
- Affected components and files.
- Acceptance criteria, each marked done, partial or not done, with evidence.
- Checks run with exact commands and results, and skipped checks with reasons.
- Known limitations and residual risks.
- PR link if one was created, otherwise the next step, for example
  "ask me to push and open a Draft PR", then review with
  `review-pr <PR number>` in a clean session.
