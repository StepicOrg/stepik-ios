---
name: review-pr
description: Independently review a StepicOrg/stepik-ios pull request against its YouTrack issue and AGENTS.md, and report prioritized findings with a verdict. Use only when the developer explicitly invokes it with a PR number or link.
argument-hint: "<1192 | #1192 | https://github.com/StepicOrg/stepik-ios/pull/1192>"
disable-model-invocation: true
---

# iOS code review

First action, before reading any file or fetching anything: take the PR number
from the input and name the chat exactly `PR #<number>` (for example
`PR #1192`), with no other words. Without a tool for that, print the line
`Chat title: PR #1192 (rename with /rename PR #1192)` with the real number.
On invalid input, skip this and ask for a corrected value.

Review the pull request as an independent second engineer. Judge it against
the YouTrack issue and `AGENTS.md`, not the author's explanation. Before step 1
read `.agents/references/agent-context.md`: input formats and access.

Input: `$ARGUMENTS`

If the line above still shows a literal placeholder, take the input from the
developer message that invoked the skill. If that message has only the number
or link, reply in Russian.

## Boundaries

- Do not edit, stage, commit, stash, reset, switch branches or clean files
  in the developer's checkout.
- `AGENTS.md`, section Working agreements, lists the GitHub writes this skill
  may make without asking. Skip them if the developer asked not to post.
- Extra tests or experiments go into an isolated worktree under the
  scratch or temp directory, never into the PR branch.

## 1. Initialize

1. Validate the PR number and check that the chat is named.
2. Fetch the phase 1 facts from the reference. If the PR does not exist, report
   the exact error and ask for context. Leave the description, reviews and
   comments for step 3.
3. Find the YouTrack key in this order: branch name, commit messages
   (`Refs:` footers), PR title, the phase 1 key query. With several distinct
   keys or none, ask the developer. Do a diff-only review only if they say so
   (the verdict then cannot exceed `Review blocked` for requirement coverage).
4. Fetch the issue and its acceptance criteria. If it is unavailable, say so
   and ask for the text.
5. Prepare an isolated checkout of the PR head. Set `REVIEW_DIR` to a new path
   outside the developer's working tree, such as your scratch directory:

   ```sh
   git fetch origin "pull/$PR/head"
   git worktree add --detach "$REVIEW_DIR" FETCH_HEAD
   ```

   If this fails or the checks need git-crypt files, do not stop: follow
   `.agents/references/review-checkout.md`. Confirm
   `git -C "$REVIEW_DIR" rev-parse HEAD` equals `headRefOid`. If the developer's
   checkout is on that exact commit with a clean tree, you may read it there
   instead. When you finish, remove the worktree
   (`git worktree remove "$REVIEW_DIR"`) or the clone you created.

## 2. Independent assessment

Form your own findings from the issue and the diff before reading the
author's explanation and existing discussion.

- Requirements: every acceptance criterion is implemented, nothing out of
  scope is changed silently. Report unagreed out-of-scope changes as P2 and
  suggest a separate linked issue. The SwiftLint cleanup commit from `AGENTS.md`
  is allowed. Put defects in the requirements themselves under
  "Requirement questions", apart from code findings.
- Architecture: the touched module's pattern and `AGENTS.md`.
- Regressions: callers of changed code, shared logic, previously accepted and
  rejected inputs, migrations, analytics, deep links, module contracts.
- Edge cases: empty, nil, error, offline, cancellation, repeated actions,
  large data, older iOS versions.
- Concurrency and memory: main-thread UI, data races, Core Data queues,
  retain cycles, task and promise lifetimes.
- API availability for every consuming target, including widgets and extensions.
- Security and privacy: secrets, logging of personal data, git-crypt files.
- Localization (English and Russian) and accessibility.
- Tests: do they cover the new behavior and fail without it? Name missing cases.

Run the relevant checks in the isolated checkout. Add temporary tests there when
a suspected defect needs proof. Record exact commands and results.

## 3. Reconcile

Now load the phase 2 data and compare it and the CI results with your findings.

- Drop findings that rest on a misreading, and say so if the author's
  explanation changed your view.
- Check every issue raised by others against the current head. Still open:
  count it in the verdict with its own priority and list it briefly with a link
  to the discussion. Fixed or no longer applicable: list it as closed in one
  line.
- Report as new only problems nobody raised yet, or ones that came back after
  their thread was resolved.
- On re-review, focus on commits after the previous review and confirm each
  earlier finding as fixed, still open or no longer applicable.
- Request all extra verification in one pass: screens, states and iOS versions.
  Ask for a test instead of a manual check where it is enough. On re-review,
  add a request only if new commits caused it.

## 4. Report

Sections: verdict, new findings by priority, open existing findings, closed
findings, requirement questions (if any), summary.

| Priority | Meaning |
| --- | --- |
| P0 Critical | Crash, data loss, security or privacy breach |
| P1 High | Functional bug, regression, unmet requirement |
| P2 Medium | Architecture, performance or maintainability problem |
| P3 Low | Non-blocking remark or suggestion |

Each new finding has: priority, `file:line` at the PR head, problem,
consequence, evidence, and a recommended fix. It is confirmed if it has
at least one of these:

- a reproduction or a failing test;
- static evidence that leaves no other reading, such as a call that cannot
  compile or a code path traced from input to failure;
- a direct conflict between the change and a requirement, a project rule
  or another part of the same documentation, with both places cited.

Mark the rest as unverified and say what would confirm it.

Verdict (count both new and existing findings):

- `Ready to merge`: no open P0 or P1, requirements are covered, and the required
  verification passed.
- `Changes requested`: an open P0 or P1, or an unmet criterion. This wins even
  when the review is incomplete; then also list what could not be reviewed.
- `Review blocked`: no open P0 or P1, but missing access, context, tooling or
  required verification prevented a full review. Say what is missing.

Required verification is the required CI checks plus the tests and manual
checks without which an acceptance criterion or a changed behavior stays
unproven. When a check:

- fails because of the PR: report a P1 finding;
- fails for another reason (the base branch fails too, or the infrastructure
  broke): report it apart from the findings, not against the PR. What it was
  meant to prove stays unproven;
- failed for an unknown reason, was skipped, has not finished, or left
  something unproven as above: run an equivalent check yourself. If you cannot,
  `Ready to merge` is not possible: choose between the other two verdicts.

Summary: PR head SHA reviewed, linked issue, checks run with commands and
results, CI status, areas not reviewed, residual risks, and what was posted
or resolved on GitHub, with links.

## 5. Publish

Do this before the final report. Commands are in
`.agents/references/github-threads.md`.

1. Read the PR head again. If it changed, review the new commits first.
2. Post the new confirmed findings as one review with the `COMMENT` event:
   a line comment per finding, so that each gets its own thread. Put a finding
   that has no line in the diff into the review body. Start each with its
   priority (`P1.`). Post nothing if there are none.
3. List unverified findings only in the report and let the developer decide.
4. Take only threads with `isResolved: false`. Never reply in or reopen
   a resolved one: if its problem is back, report a new finding with a link
   to it. Check the fix in each open thread on the current head:
   - Labeled P2 or P3, fix verified: resolve.
   - Labeled P0 or P1, or without a label, fix verified: reply
     `Fix verified on <sha>.` and leave the thread open for the developer.
   - The author replied, but the fix is missing or not verified: reply with
     what is still missing, leave the thread open.
   - The author has not replied and nothing changed: do nothing.
   - No longer applicable, or you accept the author's disagreement: reply
     with the reason, leave the thread open.

   In the report give an unlabeled thread the priority you would assign.
   It counts for the verdict but never allows resolving the thread.
   Do not repeat a reply that is already in the thread.
