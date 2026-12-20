#!/bin/bash
# Stops unless the commit may be built with secrets, then checks it out.
# Needs a checkout with all branches of origin.
#
#   ci/trusted_sha.sh <full sha> released   in dev or master
#   ci/trusted_sha.sh <full sha> any        in any branch of this repository
#
# A short SHA or a branch name could change its meaning after the review. Commits
# of forks are not in the branches of origin, so both modes refuse them.
set -euo pipefail

sha=${1:-}
mode=${2:-}

fail() {
  echo "::error::$1"
  exit 1
}

[[ $sha =~ ^[0-9a-f]{40}$ ]] || fail "Set the full 40-character commit SHA"
git cat-file -e "$sha^{commit}" 2>/dev/null || fail "Commit $sha is not in the branches of this repository"

case $mode in
  released) refs=(refs/remotes/origin/dev refs/remotes/origin/master) ;;
  any) refs=(refs/remotes/origin) ;;
  *) fail "Unknown mode '$mode'" ;;
esac

containing=$(git for-each-ref --contains "$sha" --format='%(refname:lstrip=3)' "${refs[@]}")
if [[ -z $containing ]]; then
  [[ $mode == released ]] && fail "Commit $sha is not in dev or master. Merge it first"
  fail "Commit $sha is not in the branches of this repository"
fi

git checkout --quiet --detach "$sha"
[[ -f ci/trusted_sha.sh ]] || fail "Commit $sha has no CI scripts. Choose a later commit"
echo "Commit $sha is in: $(echo "$containing" | head -5 | tr '\n' ' ')"
