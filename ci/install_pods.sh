#!/bin/bash
# Installs the pods exactly as in Podfile.lock.
# The Podfile uses the Git specs repository. Its full history takes very long to
# clone, so a clean machine gets a shallow copy, which CocoaPods finds by the URL.
set -euo pipefail

specs="$HOME/.cocoapods/repos/cocoapods"
if [[ ! -d $specs ]]; then
  git clone --quiet --depth 1 https://github.com/CocoaPods/Specs.git "$specs"
fi

bundle exec pod install --deployment
