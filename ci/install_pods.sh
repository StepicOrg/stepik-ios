#!/bin/bash
# Installs the pods exactly as in Podfile.lock.
# The Podfile uses the Git specs repository. Its authors edit published specs, for
# example to deprecate them, which changes the checksums and breaks --deployment.
# So a clean machine gets one fixed commit, which CocoaPods finds by the URL.
set -euo pipefail

# Change it together with Podfile.lock, see docs/ci.md
specs_commit=b813978d7ff08ee6c7f0840f94c05f26713244be

specs="${CP_HOME_DIR:-$HOME/.cocoapods}/repos/cocoapods"
if [[ ! -d $specs ]]; then
  git init --quiet "$specs"
  git -C "$specs" remote add origin https://github.com/CocoaPods/Specs.git
  git -C "$specs" fetch --quiet --depth 1 origin "$specs_commit"
  git -C "$specs" checkout --quiet FETCH_HEAD
fi

bundle exec pod install --deployment
