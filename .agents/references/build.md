# Build, test and lint commands

Run everything from the repository root.

## Setup

```sh
bundle install
bundle exec pod install
xcodebuild -workspace Stepic.xcworkspace -scheme 'Stepic Develop' -showdestinations
```

## Build and test

Set `SIMULATOR_ID` to an available iOS simulator UDID. Run only relevant checks.

```sh
xcodebuild -workspace Stepic.xcworkspace -scheme 'Stepic Develop' \
  -destination "platform=iOS Simulator,id=$SIMULATOR_ID" build
```

- For tests replace `build` with `test -only-testing:StepicTests` or
  `test -only-testing:StepicUITests`. UI tests launch in Russian (`ru_RU`) and
  may need network access.
- Some app unit tests need protected test configuration.
- Prefer focused Xcode checks. The Fastlane test lane clears DerivedData, runs
  CocoaPods and may notify Slack.
- For isolated model changes run `swift test --package-path StepikModel`.
  It does not need the app dependencies.

If the simulator turns but the app does not follow, send the app to
the background and open it again, then check the orientation once more.

## Lint

Use the SwiftLint version pinned in Pods. The scripts cover only
`Stepic/Sources` and `StepicUITests`. Lint other changed Swift files (Legacy,
widgets, unit tests, packages) one by one, with the path in `FILE`:

```sh
bash lint.sh Stepic
bash lint.sh StepicUITests
Pods/SwiftLint/swiftlint lint --config .swiftlint.yml "$FILE"
```

If the Pods binary is missing, report pinned lint as skipped even when
the script exits successfully. Then, if system SwiftLint is available, run
`swiftlint version` and `swiftlint lint --config .swiftlint.yml "$FILE"` for each
changed Swift file. Report the version and label the results as supplemental.

## git-crypt

If Git reports a filter error, check `command -v git-crypt` and that
the executable is in the agent's PATH. Install it with `brew install git-crypt`
if needed and authorized. Installation alone does not unlock files.
