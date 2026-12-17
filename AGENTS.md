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
checks over Fastlane lanes. Run the commands relevant to the change.

```sh
xcodebuild -workspace Stepic.xcworkspace -scheme 'Stepic Develop' \
  -destination "platform=iOS Simulator,id=$SIMULATOR_ID" build
xcodebuild -workspace Stepic.xcworkspace -scheme 'Stepic Develop' \
  -destination "platform=iOS Simulator,id=$SIMULATOR_ID" test -only-testing:StepicTests
xcodebuild -workspace Stepic.xcworkspace -scheme 'Stepic Develop' \
  -destination "platform=iOS Simulator,id=$SIMULATOR_ID" test -only-testing:StepicUITests
bash lint.sh Stepic
bash lint.sh StepicUITests
```

Use the SwiftLint version pinned in Pods with `.swiftlint.yml`.
The scripts cover only `Stepic/Sources` and `StepicUITests` respectively.
Check other changed Swift files separately.
If the Pods SwiftLint binary is missing, report lint as skipped even if the
script exits successfully. Label results from other versions as supplemental.
Resolve new warnings and errors before committing. Leave unrelated violations
alone and never disable rules just to pass lint.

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
- Follow Apple's Human Interface Guidelines for UI and check the applicable
  App Review Guidelines when changing purchases, accounts, or privacy flows.
- Group files by feature and follow local naming conventions. Give substantial
  types their own files. Keep related nested types together, including DataFlow
  requests and responses. Document non-obvious constraints and public contracts.
- Keep Assembly as the composition root for standalone modules. Inject
  dependencies there. Keep business logic testable outside views. Extract
  complex or reused rules into services or use cases. Avoid mandatory view
  models, VIPER boilerplate, new global singletons, and redundant protocols.
- Reuse existing networking, authentication, analytics, and persistence services.
  Get agreement before adding third-party dependencies or rewriting infrastructure.

## Swift

Swift and SwiftUI guidance adapted from [SwiftAgents](https://github.com/twostraws/SwiftAgents).

- Check availability against each target, including widgets and packages.
  Prefer APIs supported on its minimum OS. Guard newer APIs and preserve
  functionality on older supported versions.
- Avoid force unwraps, forced casts, and `try!`. Handle missing or invalid data
  explicitly and propagate recoverable errors.
- Prefer Swift-native operations and modern Foundation APIs such as
  `replacing(_:with:)`, `URL.documentsDirectory`, and `appending(path:)`.
- For user-facing numbers, dates, and measurements prefer `FormatStyle`,
  `formatted(...)`, or SwiftUI's `Text(_:format:)` over C-style format strings.
  Preserve wire and storage formats, including locale, precision, and time zone.
  Keep existing formatters where compatibility requires them.
- For natural-language searches over user-visible text, prefer
  `localizedStandardContains(_:)`. Preserve exact matching for identifiers.

## Swift concurrency

- Design new code for strict concurrency. Prefer structured concurrency and
  async/await. Bridge PromiseKit and callbacks at integration boundaries.
  Prefer actor isolation over introducing new GCD dispatches.
- Keep UI state on `@MainActor`. Respect `Sendable` boundaries. Never silence
  diagnostics with `@unchecked Sendable` or `nonisolated(unsafe)` without
  documenting and verifying the safety invariant.
- Tie tasks to their owner's lifetime. Propagate cancellation and prevent stale
  responses from overwriting newer state. Prefer `Task.sleep(for:)` for delays.

## SwiftUI

- Let state drive views and route actions back to the state owner. Use `@State`
  for view-owned state. Prefer a `@MainActor @Observable` model for shared
  screen state. Receive externally owned models as properties. Use `@Bindable`
  for bindings and `@Environment` for dependencies shared across a view subtree.
- Reserve `ObservableObject`, `@Published`, `@StateObject`, `@ObservedObject`,
  and `@EnvironmentObject` for compatibility with existing code or older targets.
- Extract substantial or reusable sections into separate `View` types. Prefer
  concrete view types over `AnyView`. Use stable item identities in `ForEach`.
  Avoid copying enumerated sequences when the target supports direct iteration.
- Prefer `foregroundStyle`, `clipShape(.rect(cornerRadius:))`, and the zero-
  or two-parameter `onChange` closure on iOS 17. Use `.scrollIndicators(.hidden)`
  to hide indicators. Prefer `ImageRenderer` for rendering SwiftUI content.
- Size views from their container. Avoid `UIScreen.main.bounds` for layout.
  Prefer `containerRelativeFrame` or `visualEffect` when they can replace
  `GeometryReader`. Use existing spacing and typography tokens where available.
- For programmatic scrolling on iOS 17, consider `scrollPosition(id:)` and
  `defaultScrollAnchor(_:)`. Keep compatible alternatives for newer APIs
  such as `ScrollPosition` and `Tab`.

## UIKit interoperability

- Use `UIHostingController` when presenting SwiftUI from UIKit. Keep UIKit
  in charge of existing navigation and maintain one source of truth for state.
- For self-contained SwiftUI flows, use `NavigationStack` over `NavigationView`
  and prefer `navigationDestination(for:)` for value-based routing.
- Reuse theme tokens. Bridge UIKit colors at the theme boundary and preserve
  dynamic appearance when exposing them to SwiftUI.

## Persistence

- Reuse the existing Core Data stack. Run context work on its designated queue
  using `perform`. Pass permanent `NSManagedObjectID` values or immutable
  `Sendable` snapshots across queues. Resolve IDs in the receiving context.
- Keep managed objects on their context's queue. Agree on schema changes
  and a migration plan before changing persisted data. Test upgrades using
  stores created by supported earlier versions.

## Localization and accessibility

- Add stable keys to the affected target's English and Russian
  `Localizable.strings` files. Keep placeholders consistent. Avoid dynamically
  constructed keys. Leave string catalog migration to a separate task.
- Use semantic controls. Prefer `Button` for actions and reserve tap gestures
  for interactions requiring gesture details such as location or tap count.
  Give icon-only buttons a localized title, e.g. with `.labelStyle(.iconOnly)`.
- Use Dynamic Type and check affected UI with VoiceOver, larger text,
  dark mode, and resized iPad windows.

## Modularization

- Leave Swift Package Manager setup and CocoaPods migration to separate tasks.
  Never link the same library through both managers.
- Once configured, prefer one target per independent feature in a shared local
  package. Keep app and Pods adapters in the app. Tightly coupled screens may
  stay in the existing app target.

## Xcode MCP

- When available, use `DocumentationSearch` to verify Apple API usage and
  availability. Before using workspace tools, confirm the workspace path
  belongs to this checkout and verify the scheme and destination. If they
  differ, use the CLI here without disrupting another session.
- Prefer `BuildProject` and `GetBuildLog` for build diagnostics, file diagnostics
  for focused checks, and `RenderPreview` for SwiftUI visual checks. Use snippet
  tools for isolated experiments and project-aware editing tools for changes
  to target membership when supported. Previews do not replace tests.

## Verification

- Before changing shared logic, characterize its existing behavior with tests.
  Verify backward compatibility, including edge cases and previously accepted
  or rejected inputs.
- Match checks to the change. Cover behavior and regressions. Prefer Swift Testing
  for new unit tests where supported. Maintain existing XCTest suites. Use XCTest
  UI tests for critical user journeys and interactions that unit tests cannot exercise.
- For migrated screens check initial state, interaction, cancellation, result
  delivery, navigation, and host integration.
- Review the final diff. Briefly report changes, checks run, results, and any
  skipped checks with reasons. Include residual risks and reproduction steps
  when relevant.
