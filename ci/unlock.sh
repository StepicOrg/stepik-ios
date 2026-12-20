#!/bin/bash
# Unlocks the git-crypt files with the base64 key from GIT_CRYPT_KEY.
set -euo pipefail

if [[ -z ${GIT_CRYPT_KEY:-} ]]; then
  echo "::error::The GIT_CRYPT_KEY secret is not set in this environment, see docs/ci.md"
  exit 1
fi

command -v git-crypt >/dev/null || HOMEBREW_NO_AUTO_UPDATE=1 brew install --quiet git-crypt

umask 077
key=$(mktemp "${RUNNER_TEMP:-/tmp}/git-crypt.XXXXXX")
trap 'rm -f "$key"' EXIT
printf '%s' "$GIT_CRYPT_KEY" | base64 -D > "$key"
git-crypt unlock "$key"
