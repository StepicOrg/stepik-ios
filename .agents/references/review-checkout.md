# Review checkout recovery

Use this when `git worktree add` from `review-pr` fails or the checks need
unlocked git-crypt files. Those files stay encrypted in a new worktree, and
checkout can fail with a smudge error even when the main checkout is unlocked.

Use a local clone and unlock it with the existing key, without printing
protected content:

```sh
KEY="$(git rev-parse --path-format=absolute --git-common-dir)/git-crypt/keys/default"
git clone --no-checkout "$(git rev-parse --show-toplevel)" "$REVIEW_DIR"
git -C "$REVIEW_DIR" remote set-url origin "$(git remote get-url origin)"
git -C "$REVIEW_DIR" fetch origin "pull/$PR/head"
git -C "$REVIEW_DIR" checkout --detach FETCH_HEAD
(cd "$REVIEW_DIR" && git-crypt unlock "$KEY")
```

- If no key exists, report checks that need protected files as skipped.
- If no isolated checkout can be created (for example the sandbox blocks
  writes to `.git`), do not stop: review the PR diff, report build, tests
  and local checks as skipped, and say why.
