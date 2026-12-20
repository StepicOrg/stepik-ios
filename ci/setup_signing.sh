#!/bin/bash
# Creates a temporary keychain and the key files for fastlane and passes them to
# the next steps. ci/cleanup.sh removes everything.
set -euo pipefail

missing=()
for name in APPSTORE_KEY MATCH_GIT_PRIVATE_KEY; do
  [[ -n ${!name:-} ]] || missing+=("$name")
done
if (( ${#missing[@]} )); then
  echo "::error::Secrets are not set in this environment: ${missing[*]}, see docs/ci.md"
  exit 1
fi

umask 077
directory="$RUNNER_TEMP/signing"
mkdir -p "$directory"
printf '%s\n' "$APPSTORE_KEY" > "$directory/appstore.p8"
printf '%s\n' "$MATCH_GIT_PRIVATE_KEY" > "$directory/match_key"

# The published host key of GitHub, https://api.github.com/meta
mkdir -p "$HOME/.ssh"
echo "github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl" >> "$HOME/.ssh/known_hosts"

keychain="$directory/ci.keychain-db"
password=$(openssl rand -hex 24)
echo "::add-mask::$password"
security create-keychain -p "$password" "$keychain"
security set-keychain-settings -lut 21600 "$keychain"
security unlock-keychain -p "$password" "$keychain"
security list-keychains -d user -s "$keychain" "$HOME/Library/Keychains/login.keychain-db"
security default-keychain -d user -s "$keychain"

# FL_UNLOCK_KEYCHAIN_PATH: the lanes unlock the login keychain by default.
{
  echo "APPSTORE_KEY_FILEPATH=$directory/appstore.p8"
  echo "MATCH_GIT_PRIVATE_KEY=$directory/match_key"
  echo "MATCH_KEYCHAIN_NAME=$keychain"
  echo "MATCH_KEYCHAIN_PASSWORD=$password"
  echo "KEYCHAIN_PASSWORD=$password"
  echo "FL_UNLOCK_KEYCHAIN_PATH=$keychain"
} >> "$GITHUB_ENV"
