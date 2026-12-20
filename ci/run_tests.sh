#!/bin/bash
# Runs the app tests and keeps the results in two places:
#   $RUNNER_TEMP/private  raw log and xcresult, only for the private storage
#   $RUNNER_TEMP/public   cleaned log
#
# ONLY_TESTING has space-separated identifiers for -only-testing, such as
# "StepicTests StepicUITests/SceneRoutingTests".
set -euo pipefail

read -ra identifiers <<< "${ONLY_TESTING:-StepicTests}"
arguments=()
for identifier in "${identifiers[@]}"; do
  if [[ ! $identifier =~ ^Stepic(UI)?Tests(/[A-Za-z0-9_]+){0,2}$ ]]; then
    echo "::error::Wrong test identifier, expected StepicTests or StepicUITests/Class/method"
    exit 1
  fi
  arguments+=("-only-testing:$identifier")
done

# The newest iOS runtime that this Xcode can use.
simulator=$(xcrun simctl list devices available --json | ruby -rjson -e '
  runtimes = JSON.parse($stdin.read)["devices"].select { |name, _| name.include?("SimRuntime.iOS-") }
  devices = runtimes.sort_by { |name, _| name.scan(/\d+/).map(&:to_i) }.reverse.flat_map(&:last)
  phone = devices.find { |device| device["name"].start_with?("iPhone") }
  abort("::error::No iPhone simulator is available") unless phone
  puts phone["udid"]')

private="$RUNNER_TEMP/private"
public="$RUNNER_TEMP/public"
mkdir -p "$private" "$public"

status=0
xcodebuild test \
  -workspace Stepic.xcworkspace -scheme "Stepic Develop" \
  -destination "platform=iOS Simulator,id=$simulator" \
  -parallel-testing-enabled NO \
  -resultBundlePath "$private/tests.xcresult" \
  "${arguments[@]}" CODE_SIGN_IDENTITY=- \
  > "$private/xcodebuild.log" 2>&1 || status=$?

# Only results and errors: the full log may quote encrypted sources.
{ grep -E "error:|Test Case .* (passed|failed)|Executed [0-9]+ test|^(✔|✘)|\*\* TEST" "$private/xcodebuild.log" || true; } |
  ruby ci/sanitize.rb | tee "$public/tests.log"
exit "$status"
