# Stepik iOS

Edit shared instructions here. `CLAUDE.md` imports this file.

## Working agreements

- Reply in the user's language. Write documentation, code comments, and commits in English.
- Before editing, check `git status -sb`, `git diff --name-status`, and
  `git diff --cached --name-status`. Investigate discrepancies without
  modifying unrelated files or exposing protected content.
- Verify APIs, models, and services against the checkout before proposing
  integrations. Never infer capabilities from names alone. Distinguish
  verified facts from assumptions, especially when documentation is stale.
  Ask only about material ambiguities the task and repository cannot resolve.
- Keep changes small and independently verifiable. Avoid unrelated refactoring,
  formatting, renames, and dependency updates.
- You may create local branches, edit files, build, run local checks, and make
  local commits independently. Preserve user work, including staged changes.
  Never stash others' work, run `git reset --hard` or `git clean`, or force-push
  without explicit authorization.
- Require explicit authorization for external writes (including tracker updates,
  pushes, and opening or merging PRs), tags, access or signing changes,
  distribution, and store submissions.
- Keep secrets, personal details, private links, and internal operational notes
  out of public files, logs, diffs, and reports. Respect git-crypt rules.

## Git workflow

- Reuse a suitable task branch. Otherwise branch from `dev`, or from `master`
  for an urgent production hotfix. Use a separate checkout for concurrent work.
- Name branches `<type>/<initial-and-surname>/<issue-key>`. Use feature, fix,
  hotfix, chore, refactor, docs, or test. Ask for missing identifiers only when
  creating a branch. Never invent a ticket.
- Review the staged diff and commit only your task changes. Use Conventional
  Commits. When a ticket exists, include its key in a `Refs:` footer.

  ```text
  fix(filters): preserve selection on reopen

  Refs: APPS-1234
  ```

- Integrate through a PR to the base branch. Never commit or push directly to
  `dev` or `master`. Carry released hotfixes back to `dev` through a PR.

## Project and build

Provide complete, reproducible commands for setup, builds, and tests.
Include required parameters and explain how to obtain environment-specific values.

Use `Stepic.xcworkspace` and the `Stepic Develop` scheme by default.
`Stepic Release` is for release candidates. Store archives use
`Stepic Production` with `Production Release`.

Some Swift sources and configuration files are encrypted with git-crypt.
If required files are locked, report the blocked checks and continue independent
work. Never substitute stubs, print protected contents, or change encryption rules
as a workaround.

From the repository root, use the Ruby in `.ruby-version` and locked dependencies.
Run setup only when needed. Inspect unexpected lockfile changes before committing.

```sh
bundle install
bundle exec pod install
xcodebuild -workspace Stepic.xcworkspace -scheme 'Stepic Develop' -showdestinations
```

Set `SIMULATOR_ID` to an available iOS simulator UDID. Prefer focused Xcode
checks over Fastlane lanes. Substitute `-only-testing:StepicUITests` for UI tests.

```sh
xcodebuild -workspace Stepic.xcworkspace -scheme 'Stepic Develop' \
  -destination "platform=iOS Simulator,id=$SIMULATOR_ID" build
xcodebuild -workspace Stepic.xcworkspace -scheme 'Stepic Develop' \
  -destination "platform=iOS Simulator,id=$SIMULATOR_ID" test -only-testing:StepicTests
bash lint.sh Stepic
bash lint.sh StepicUITests
```

Follow `.swiftlint.yml`. The scripts cover only `Stepic/Sources` and
`StepicUITests` respectively. Check other changed Swift files separately.
If the Pods SwiftLint binary is missing, report lint as skipped even if the
script exits successfully.

## Architecture

- **Target platform: iOS 17.0 and Swift 6.** During migration, check the actual
  target settings and preserve build compatibility. Change deployment targets
  or Swift language modes only in an explicitly scoped migration.
- UIKit modules in `Stepic/Sources/Modules` often use Clean Swift
  (View → Interactor → Presenter → View). `Stepic/Legacy` also contains MVC,
  services, and persistence. Follow local patterns for maintenance.
- Prefer SwiftUI for new screens and components where supported. Migrate
  incrementally within task scope. Preserve behavior, analytics, deep links,
  and module input/output contracts unless the task changes them.
- Keep Assembly as the composition root for standalone modules. Inject
  dependencies there. Use `UIHostingController` when presenting SwiftUI from
  UIKit. Keep UIKit in charge of existing navigation. Reserve `NavigationStack`
  for flows that own their navigation.
- Let state drive views and route actions back to the state owner. Use `@State`
  for view-owned state. Prefer a `@MainActor @Observable` model for shared
  screen state. Receive an externally owned model as a property and use
  `@Bindable` for bindings. Keep a single source of truth across UI frameworks.
- Keep business logic testable outside views. Extract complex or reused rules
  into services or use cases. Avoid mandatory view models, VIPER boilerplate,
  new global singletons, and protocols without a concrete boundary.
- Reuse existing networking, authentication, analytics, and Core Data services.
  Adapt callbacks and PromiseKit at boundaries. Get agreement before adding
  third-party dependencies or rewriting infrastructure.

## Swift and SwiftUI

Adapted from [SwiftAgents](https://github.com/twostraws/SwiftAgents).

- Prefer structured concurrency and async/await. Respect cancellation, actor
  isolation, and `Sendable` boundaries. Never silence diagnostics with
  `@unchecked Sendable` or `nonisolated(unsafe)` without documenting and
  verifying the safety invariant.
- Prefer Swift-native APIs and typed formatting available on the minimum OS.
  Guard newer APIs and preserve functionality on supported versions.
- Keep view bodies small, extract reusable views, use stable list identities,
  and prefer concrete view types over `AnyView`.
- Localize new user-facing strings through the existing localization system.
  Use theme tokens, semantic controls, Dynamic Type, and accessible labels.
  Check VoiceOver, dark mode, and iPad layouts for affected UI.

## Modularization

- Leave Swift Package Manager setup and CocoaPods migration to separate tasks.
  Never link the same library through both managers.
- Once configured, prefer one target per independent feature in a shared local
  package. Keep app and Pods adapters in the app. Tightly coupled screens may
  stay in the existing app target.

## Verification

- Before changing shared logic, characterize its existing behavior with tests.
  Verify backward compatibility, including edge cases and previously accepted
  or rejected inputs.
- Match checks to the change. Cover behavior and regressions. Prefer Swift Testing
  for new unit tests where supported. Maintain XCTest suites and use XCTest for UI.
- For migrated screens check initial state, interaction, cancellation, result
  delivery, navigation, and host integration.
- Review the final diff. Briefly report changes, checks run, results, and any
  skipped checks with reasons. Include residual risks and reproduction steps
  when relevant.
