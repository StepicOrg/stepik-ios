# Stepik iOS

Edit shared instructions here. `CLAUDE.md` imports this file.

## Repository map

| Area | Entry points |
| --- | --- |
| App screens and shared UI | `Stepic/Sources/Modules/`, `Stepic/Sources/Views/`, `Stepic/Theme/` |
| Services and subsystems | `Stepic/Sources/Services/`, `Stepic/Sources/Frameworks/` |
| Legacy MVC and startup | `Stepic/Legacy/Controllers/`, `Stepic/Legacy/AppDelegate.swift` |
| API and analytics | `Stepic/Legacy/Model/Network/`, `Stepic/Legacy/Analytics/` |
| Shared models and package tests | `StepikModel/` |
| Extensions | `StepicWidget/`, `StickerPackExtension/` |
| App tests | `StepicTests/`, `StepicUITests/` |
| Module templates and release automation | `Templates/stepik-module/`, `fastlane/` |
| CI workflows and scripts | `.github/workflows/`, `ci/`, `docs/ci.md` |
| Project documentation | `docs/` |
| Agent skills (Codex and Claude Code) | `.agents/skills/`, `.agents/README.md` |

## Working agreements

- Reply in the user's language. Write documentation, code comments, commits,
  and everything posted to GitHub (PR titles and descriptions, review
  comments, replies) in English. On GitHub, keep it short and factual:
  the fact, the location, the consequence, the fix. No diff retelling
  or pleasantries.
- Before editing, check `git status -sb`, `git diff --name-status`, and
  `git diff --cached --name-status`. Investigate discrepancies without
  modifying unrelated files or exposing protected content.
- Verify APIs, models, and services against the checkout before proposing
  integrations. Never infer capabilities from names alone. Distinguish
  verified facts from assumptions, especially when documentation is stale.
  Ask only about material ambiguities the task and repository cannot resolve.
- Keep changes small and independently verifiable. Avoid unrelated refactoring,
  formatting, renames, and dependency updates. The only exception is the
  SwiftLint cleanup of changed files described in Project and build.
- Keep to the issue's scope. When a request in the session goes beyond it
  (a UI change, a feature or a fix the issue does not ask for), say so
  before doing it and offer to draft a separate issue linked to the current
  one. Add it to the current branch only if the developer confirms after
  the warning, and mention it in the PR.
- When the requirements look wrong (contradictory, incomplete, or at odds
  with the design, the code, Apple guidelines or earlier decisions), do not
  pick an interpretation or change them silently. Describe the problem and
  the options, recommend one, and ask the developer to settle it with the
  issue author. Continue with unaffected work meanwhile. Record the decision
  in the issue (the developer, or the agent on request) and cite it in the
  report and the PR.
- You may create local branches, edit files, build, run local checks, and make
  local commits independently. Preserve user work, including staged changes.
  Never stash others' work, run `git reset --hard` or `git clean`, or force-push
  without explicit authorization.
- Require explicit authorization for external writes (including tracker updates,
  pushes, and opening or merging PRs), tags, access or signing changes,
  distribution, and store submissions.
- Two requests already include the authorization for the writes listed here.
  Do not ask again for them:
  - A request to fix review findings covers the commits, a regular push
    of the task branch, and replies in the review threads of its PR.
  - Running `review-pr` covers publishing confirmed findings as a regular
    comment (never an approval or a change request), replies in open
    threads, and resolving threads labeled P2 or P3 whose fix is verified
    on the current PR head.

  Everything else still needs a direct request: publishing unconfirmed
  findings, opening a PR, approving, merging, and YouTrack changes.
- Publish builds (TestFlight and App Store) only with the Fastlane lanes from
  `docs/fastlane.md`. Do not upload, distribute or submit with Xcode, `altool`,
  Transporter, the App Store Connect website or API, or your own scripts unless
  asked by the user. If a lane fails or does not cover the case, stop and report
  it. Do not work around it. This rule does not replace the authorization above.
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

- Title PRs `[<issue-key>] <type>(<scope>): <summary>`, for example
  `[APPS-1234] fix(filters): preserve selection on reopen`. Match the type
  to the branch and the main commit, use the imperative mood and keep the
  title within 72 characters. Without a ticket, omit the `[<issue-key>]`
  prefix.
- Use `.github/pull_request_template.txt` for PRs to the base branch. Include
  the issue key and description. Keep private links out of public PRs.
- The author replies `Fixed in <sha>` in the review thread or explains
  a disagreement, and leaves the thread open. On re-review the reviewing agent
  resolves only threads labeled P2 or P3 whose fix it verified on the current
  PR head. The developer resolves P0, P1 and unlabeled threads. Step 5
  of `review-pr` defines the replies for each case.
- Never commit or push directly to `dev` or `master`. For regular releases,
  open a PR from `dev` to `master` and tag the approved commit on `master`
  only when authorized. No `release/*` branch is required. Return released
  hotfixes to `dev` through a separate PR.

## Project and build

Provide complete, reproducible commands for setup, builds, and tests.
Include required parameters and explain how to obtain environment-specific values.

Use `Stepic.xcworkspace` and the `Stepic Develop` scheme by default.
`Stepic Develop` is never distributed. `Stepic Release` goes only to internal
TestFlight. `Stepic Production` goes to internal and external TestFlight and the
App Store.

Check `.gitattributes` for git-crypt paths. If Git reports a filter error,
check `command -v git-crypt` and the executable's availability in the agent's
PATH. Install it with `brew install git-crypt` if needed and authorized.
Installation alone does not unlock files. If status or diffs fail, defer edits
until you can verify the working tree. Never bypass filters or use stubs.
When required sources or configuration are locked, report affected checks
as skipped and continue independent work without printing protected content.

From the repository root, use the Ruby in `.ruby-version` and locked dependencies.
Run setup only when needed. Inspect unexpected lockfile changes before committing.

```sh
bundle install
bundle exec pod install
xcodebuild -workspace Stepic.xcworkspace -scheme 'Stepic Develop' -showdestinations
```

Set `SIMULATOR_ID` to an available iOS simulator UDID. Run only relevant checks.
The `implement` skill defines which ones are required on finished code.
UI tests launch in Russian (`ru_RU`) and may need network access. Some app unit
tests need protected test configuration. Prefer focused Xcode checks. The
Fastlane test lane clears DerivedData, runs CocoaPods and may notify Slack.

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

For isolated model changes, run `swift test --package-path StepikModel` from
the root. This uses the package manifest without installing app dependencies.

Use the SwiftLint version pinned in Pods with `.swiftlint.yml`. The scripts cover
only `Stepic/Sources` and `StepicUITests`. Lint other changed Swift files directly
(including Legacy, widgets, unit tests and packages). Set `FILE` to each changed
Swift file's repository-relative path and run from the root.

```sh
Pods/SwiftLint/swiftlint lint --config .swiftlint.yml "$FILE"
```

If the Pods binary is missing, report pinned lint as skipped even when the script
exits successfully. In that case, if system SwiftLint is available, run `swiftlint version` and
`swiftlint lint --config .swiftlint.yml "$FILE"` for each changed Swift file.
Report the version and label these diagnostics as supplemental.
Resolve new warnings and errors. In each Swift file you change, also fix
the violations that were there before, if there are at most 10 of them in
the file. You may skip an old violation, never a new one, if fixing it makes
the code harder to read. For each one skipped, report the file, the rule and
what exactly would become harder to read. Commit this cleanup separately,
for example `style(lint): fix SwiftLint violations in <file>`.
With more than 10, leave the old ones alone and mention the file in the report.
Leave violations in files you do not change alone. Never disable rules to pass
lint or run bulk `autocorrect.sh` without explicit approval.

## Migration status

- **Goal: iOS 17.0 and Swift 6.** Current build compatibility takes precedence.
  Check the affected target's deployment target and Swift language mode in
  `Stepic.xcodeproj/project.pbxproj`, plus `Podfile` or `StepikModel/Package.swift`
  as applicable. Check effective settings for the selected configuration.
- Apply modern API and concurrency guidance within those constraints. Guard
  newer APIs and preserve functionality on earlier supported versions. Change
  deployment targets or language modes only in a dedicated migration.

## Architecture

Choose the first applicable approach unless the task explicitly changes architecture.

1. For fixes, preserve the module's pattern. Existing UIKit modules commonly use
   Clean Swift (View → Interactor → Presenter → View) or legacy MVC.
2. For additions to an existing flow, reuse its navigation, services, layout
   conventions and async boundaries. Avoid rewriting existing PromiseKit chains.
3. For independent screens, prefer SwiftUI when the target supports the required
   APIs. Otherwise use UIKit. For a matching Clean Swift module, optionally use
   Generamba with `Rambafile` and `Templates/stepik-module/`. Verify generated
   files and target membership.

- Preserve behavior, analytics, deep links, and module input/output contracts
  unless the task changes them.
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

- Check availability for each consuming target, including widgets and packages.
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

- The legacy `CoreDataHelper.shared.context` runs on the main queue. Prefer
  existing storage abstractions over new dependencies on this deprecated helper.
  Check `Stepic/Sources/Services/StorageManagers/` for feature storage and
  `PersistenceQueuesService` for queued view events.
- Reuse the existing Core Data stack. Run context work on its designated queue
  using `perform`. Pass permanent `NSManagedObjectID` values or immutable
  `Sendable` snapshots across queues. Resolve IDs in the receiving context.
- Keep managed objects on their context's queue. Agree on schema changes
  and a migration plan before changing persisted data. Version schema changes
  in `Stepic/Legacy/Model/Model.xcdatamodeld` and test upgrades from older stores.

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

- The app consumes `StepikModel` as a local CocoaPod. Its Swift package supports
  standalone development and tests. Defer Swift Package Manager integration
  in the app and any CocoaPods migration to dedicated tasks.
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
- Match checks to the change. Extend existing suites in their local style
  (XCTest or Quick/Nimble, with Mockingjay for network stubs). Prefer Swift
  Testing for new unit suites when the toolchain and test target support it.
  Use XCTest UI tests for critical journeys and interactions unit tests cannot cover.
- For migrated screens check initial state, interaction, cancellation, result
  delivery, navigation, and host integration.
- Review the final diff. Briefly report changes, checks run, results, and any
  skipped checks with reasons. Include residual risks and reproduction steps
  when relevant.
