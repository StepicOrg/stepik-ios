---
name: review-pr
description: Independently review a StepicOrg/stepik-ios pull request against its YouTrack issue and AGENTS.md, and report prioritized findings with a merge verdict. Use only when the developer explicitly invokes it with a PR number or link (for example 1192 or #1192).
argument-hint: "<1192 | #1192 | https://github.com/StepicOrg/stepik-ios/pull/1192>"
disable-model-invocation: true
---

# iOS code review

First action, before reading any file or fetching anything: take the PR number
from the input and name the chat exactly `PR #<number>` (for example
`PR #1192`), with no other words. Without a tool for that, print the line
`Chat title: PR #1192 (rename with /rename PR #1192)` with the real number.
On invalid input, skip this and ask for a corrected value.

Review one pull request as an independent second engineer. Judge it against
the original YouTrack issue and `AGENTS.md`, not against the author's
explanation. Read `.agents/references/agent-context.md` before step 1. It
defines input formats, chat naming, and how to reach GitHub and YouTrack.

Input: `$ARGUMENTS`

If the line above still shows a literal placeholder, take the input from the
developer message that invoked the skill.

If the developer's message has only the number or link, reply in Russian.
Otherwise reply in the language of the message. Write everything posted
to GitHub in English.

## Boundaries

- Read-only toward the PR's code and the developer's work. Do not edit, stage,
  commit, stash, reset, switch branches or clean files in the developer's
  checkout.
- Running this skill covers only the GitHub writes in step 5: confirmed
  findings as a regular comment, replies in existing threads, and resolving
  verified P2 and P3 threads. Do not ask again for them, unless the developer
  asked not to post.
- Do not push, open a PR, request changes, approve or merge, do not post
  unconfirmed findings, and do not change YouTrack, unless the developer asks
  for that in this session.
- Extra tests or experiments go into an isolated worktree under the
  scratch or temp directory, never into the PR branch.

## 1. Initialize

1. Parse and validate the PR number. On invalid input stop and ask.
2. Check that the chat is named as described above.
3. Fetch the phase 1 facts from the reference: metadata without the
   description, commits, files, diff and check status. Use the GitHub
   source order from the reference: if `gh` fails, try a GitHub MCP server
   and a browser before asking the developer. If the PR does not exist,
   report the exact error and ask for context.
4. Do not read the PR description, reviews or comments yet.
5. Find the YouTrack key in this order: branch name, commit messages
   (`Refs:` footers), PR title, then keys extracted from the PR description
   with the phase 1 key-only query. One distinct key: use it. Several
   or none: ask the developer and continue with a diff-only review only if
   they say so (verdict then cannot exceed `Review blocked` for
   requirement coverage).
6. Fetch the issue and its acceptance criteria. If it is unavailable, say so
   and ask for the text.
7. Prepare an isolated checkout of the PR head:

   ```sh
   git fetch origin "pull/$PR/head"
   git worktree add --detach "$REVIEW_DIR" FETCH_HEAD
   ```

   Set `REVIEW_DIR` to a new path outside the developer's working tree, such
   as your scratch directory. Confirm `git -C "$REVIEW_DIR" rev-parse HEAD`
   equals `headRefOid`. If the developer's checkout is already on that exact
   commit with a clean tree, you may read it there instead. Remove the
   worktree when you finish (`git worktree remove "$REVIEW_DIR"`).
   git-crypt files stay encrypted in a new worktree, and checkout can fail
   with a smudge error even when the main checkout is unlocked. Then use a
   local clone instead and unlock it with the existing key, without
   printing protected content:

   ```sh
   KEY="$(git rev-parse --path-format=absolute --git-common-dir)/git-crypt/keys/default"
   git clone --no-checkout "$(git rev-parse --show-toplevel)" "$REVIEW_DIR"
   git -C "$REVIEW_DIR" remote set-url origin "$(git remote get-url origin)"
   git -C "$REVIEW_DIR" fetch origin "pull/$PR/head"
   git -C "$REVIEW_DIR" checkout --detach FETCH_HEAD
   (cd "$REVIEW_DIR" && git-crypt unlock "$KEY")
   ```

   If no key exists, report checks that need protected files as skipped.
   Remove a clone you created when you finish.

   If no isolated checkout can be created (for example the sandbox blocks
   writes to `.git`), do not stop: review the diff from step 3, report
   build, tests and local checks as skipped, and say why.

## 2. Independent assessment

Form your own findings from the issue and the diff before reading the
author's explanation and existing discussion.

- Requirements: every acceptance criterion is implemented, nothing out of
  scope is changed silently. Report unagreed out-of-scope changes as P2 and
  suggest a separate linked issue. A separate SwiftLint cleanup commit
  in changed files is allowed by `AGENTS.md`. Report defects in the requirements
  themselves under "Requirement questions", apart from code findings.
- Architecture: follows the touched module's pattern and `AGENTS.md`.
- Regressions: callers of changed code, shared logic, previously accepted
  and rejected inputs, migrations, analytics, deep links, module contracts.
- Edge cases: empty, nil, error, offline, cancellation, repeated actions,
  large data, older iOS versions.
- Concurrency and memory: main-thread UI, data races, Core Data queues,
  retain cycles, task and promise lifetimes.
- API availability for every consuming target, including widgets and
  extensions.
- Security and privacy: secrets, logging of personal data, git-crypt files.
- Localization (English and Russian) and accessibility, where applicable.
- Tests: do they cover the new behavior and fail without it? Name missing
  cases.

Run the relevant checks yourself in the isolated checkout (`AGENTS.md`,
sections Project and build, Verification). Add temporary tests there when a
suspected defect needs proof. Record exact commands and results.

## 3. Reconcile

Now load the phase 2 data from the reference: PR description, reviews and
comments. Compare them and the CI results with your findings.

- Drop findings that rest on a misreading, and say so if the author's
  explanation changed your view.
- Check every issue already raised by others against the current head.
  Still open: count it in the verdict with its own priority, and list it
  briefly under "Open existing findings" with a link to the discussion
  instead of repeating the full write-up. Fixed or no longer applicable:
  list it as closed in one line.
- Report as new findings only problems nobody raised yet, or ones that came
  back after their thread was resolved.
- For a re-review, focus on commits after the previous review and confirm
  each earlier finding as fixed, still open or no longer applicable.
- Give all requests for extra verification in one pass: list the screens,
  states and iOS versions together. Where a test is enough, ask for a test
  instead of a manual check. On re-review, add a new request only if new
  commits caused it.

## 4. Report

Start with the verdict, then findings sorted by priority.

| Priority | Meaning |
| --- | --- |
| P0 Critical | Crash, data loss, security or privacy breach |
| P1 High | Functional bug, regression, unmet requirement |
| P2 Medium | Architecture, performance or maintainability problem |
| P3 Low | Non-blocking remark or suggestion |

Sections: verdict, new findings, open existing findings, closed findings,
requirement questions (if any), then the summary below.

Each new finding has: priority, `file:line` at the PR head, problem,
consequence, evidence, and a recommended fix. A finding is confirmed if it has
at least one of these:

- a reproduction or a failing test;
- static evidence that leaves no other reading, such as a call that cannot
  compile or a code path traced from input to failure;
- a direct conflict between the change and a requirement, a project rule
  or another part of the same documentation, with both places cited.

Mark everything else as unverified and say what would confirm it.

Verdict:

- `Ready to merge`: no open P0 or P1 finding, new or existing,
  requirements are covered, and the required verification passed.
- `Changes requested`: at least one open P0 or P1 finding, new or existing,
  or an unmet criterion. This wins even when the review is incomplete; then
  also list what could not be reviewed.
- `Review blocked`: no open P0 or P1 finding, but missing access, context,
  tooling or required verification prevented a full review. Say what
  is missing.

Required verification is the required CI checks plus the tests and manual
checks without which an acceptance criterion or a changed behavior stays
unproven. Handle gaps in it like this:

- A check fails because of the PR: report a P1 finding.
- A check fails for another reason (it also fails on the base branch, or
  the infrastructure broke): report it apart from the findings. It does not
  count against the PR, but what it was meant to prove is still unproven.
- A check failed for an unknown reason, was skipped or has not finished,
  or its result is unproven as above: run an equivalent check yourself.
  If you cannot, `Ready to merge` is not possible: choose between the other
  two verdicts by their definitions above.

End with: PR head SHA reviewed, linked issue, checks run with commands and
results, CI status, areas not reviewed, residual risks, and what was posted
or resolved on GitHub, with links.

## 5. Publish

Do this before the final report, without asking. Commands are in the reference,
section GitHub.

1. Read the PR head again. If it is not the commit you reviewed, review
   the new commits first.
2. Post the new confirmed findings as one review with the `COMMENT` event:
   a line comment per finding, so that each gets its own thread. Put a finding
   that has no line in the diff into the review body. Start each finding with
   its priority (`P1.`). Post nothing if there are no new confirmed findings.
3. Do not post findings marked as unverified. List them in the report and
   let the developer decide.
4. Take only threads with `isResolved: false`. Never reply in or reopen
   a resolved one. If its problem is back, report a new finding with a link
   to that thread. For each open thread, check the fix on the current head:
   - Labeled P2 or P3, fix verified: resolve the thread.
   - Labeled P0 or P1, or without a label, fix verified: reply
     `Fix verified on <sha>.` and leave the thread open for the developer.
   - The author replied, but the fix is missing or not verified: leave
     the thread open and reply with what is still missing.
   - The author has not replied and nothing changed: do nothing.
   - No longer applicable, or you accept the author's disagreement: reply
     with the reason and leave the thread open.

   For a thread without a label, give the priority you would assign in the
   report. It counts for the verdict but never allows resolving the thread.
   Do not repeat a reply that is already in the thread.
