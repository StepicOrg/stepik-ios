#!/bin/bash
# Removes signing assets and private results after a job, also a failed one.
# Runs only on GitHub runners: it deletes all provisioning profiles of the user.
set -uo pipefail

if [[ ${GITHUB_ACTIONS:-} != true || -z ${RUNNER_TEMP:-} ]]; then
  echo "ci/cleanup.sh runs only in GitHub Actions"
  exit 1
fi

keychain="$RUNNER_TEMP/signing/ci.keychain-db"
if [[ -f $keychain ]]; then
  security default-keychain -d user -s "$HOME/Library/Keychains/login.keychain-db"
  security delete-keychain "$keychain"
fi

rm -rf "$RUNNER_TEMP/signing" "$RUNNER_TEMP"/git-crypt.* "$RUNNER_TEMP/private" \
  "$HOME/Library/MobileDevice/Provisioning Profiles" \
  "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles" \
  "$HOME/Library/Logs/gym" \
  artifacts .git/git-crypt
