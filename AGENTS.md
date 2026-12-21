# Stepik iOS

Edit shared instructions here. `CLAUDE.md` imports this file.

## Repository map

- App screens and shared UI: `Stepic/Sources/Modules/`, `Stepic/Sources/Views/`, `Stepic/Theme/`
- Services and subsystems: `Stepic/Sources/Services/`, `Stepic/Sources/Frameworks/`
- Legacy MVC and startup: `Stepic/Legacy/Controllers/`, `Stepic/Legacy/AppDelegate.swift`
- API and analytics: `Stepic/Legacy/Model/Network/`, `Stepic/Legacy/Analytics/`
- Shared models and package tests: `StepikModel/`
- Extensions: `StepicWidget/`, `StickerPackExtension/`
- App tests: `StepicTests/`, `StepicUITests/`
- Module templates and release automation: `Templates/stepik-module/`, `fastlane/`
- CI workflows and scripts: `.github/workflows/`, `ci/`, `docs/ci.md`
- Agent skills and references: `.agents/`, `.agents/README.md`

## Working agreements

- Reply in the user's language. Write documentation, code comments, commits
  and everything posted to GitHub in English. On GitHub state only the fact,
  location, consequence and fix, without diff retelling or pleasantries.
- Before editing, check `git status -sb`, `git diff --name-status`, and
  `git diff --cached --name-status`. Investigate discrepancies without
  modifying unrelated files or exposing protected content.
- Verify APIs, models, and services in the checkout before proposing
  integrations. Never infer capabilities from names alone. Separate verified
  facts from assumptions, especially when documentation is stale. Ask only
  about material ambiguities the task and repository cannot resolve.
- Keep changes small and independently verifiable. Avoid unrelated refactoring,
  formatting, renames, and dependency updates, except the SwiftLint cleanup
  from Project and build.
- Keep to the issue's scope. When a request in the session goes beyond it
  (a UI change, a feature or a fix the issue does not ask for), say so before
  doing it and offer to draft a separate linked issue. Do it on the current
  branch only if the developer confirms after the warning, and mention it
  in the PR.
- When requirements are contradictory, incomplete, or at odds with the design,
  the code, Apple guidelines or earlier decisions, do not pick an interpretation
  or change them silently. Describe the problem and the options, recommend one,
  and ask the developer to settle it with the issue author. Continue unaffected
  work. The decision goes into the issue (written by the developer, or the agent
  on request), the report and the PR.
- You may create local branches, edit files, build, run local checks, and
  commit locally. Preserve user work, including staged changes. Never stash
  others' work, run `git reset --hard` or `git clean`, or force-push without
  explicit authorization.
- Require explicit authorization in the current session for external writes
  (including tracker updates, comments, pushes, and opening, editing, approving
  or merging PRs), tags, access or signing changes, distribution, and store
  submissions. Authorization from an earlier session does not count. Two
  requests already include authorization, so do not ask again for:
  - a request to fix review findings: commits, a regular push of the task
    branch, and replies in the review threads of its PR;
  - running `review-pr`: publishing confirmed findings as a regular comment
    (never an approval or a change request), replies in open threads, and
    resolving threads labeled P2 or P3 whose fix is verified on the current
    PR head.

  Everything else still needs a direct request, including publishing
  unconfirmed findings.
- Publish builds (TestFlight and App Store) only with the Fastlane lanes from
  `docs/fastlane.md`. Do not upload, distribute or submit with Xcode, `altool`,
  Transporter, the App Store Connect website or API, or your own scripts unless
  asked by the user. If a lane fails or does not cover the case, stop and report
  it. Do not work around it. Lanes still need the authorization above.
- Keep secrets, personal details, private links, and internal operational notes
  out of public files, PRs, logs, diffs, and reports.

## Git workflow

- Reuse a suitable task branch. Otherwise branch from `dev`, or from `master`
  for an urgent production hotfix. Use a separate checkout for concurrent work.
- Name branches `<type>/<initial-and-surname>/<issue-key>` with the type
  feature, fix, hotfix, chore, refactor, docs, or test. Ask for missing
  identifiers only when creating a branch. Never invent a ticket.
- Stage and commit only your task changes. Review the staged diff first. Use
  Conventional Commits, with the ticket key, if any, in a `Refs:` footer:

  ```text
  fix(filters): preserve selection on reopen

  Refs: APPS-1234
  ```

- Title PRs `[<issue-key>] <type>(<scope>): <summary>`, for example
  `[APPS-1234] fix(filters): preserve selection on reopen`. Use the imperative
  mood and at most 72 characters. Without a ticket, omit the prefix. Use the type
  of the main commit: `feat` on a `feature/` branch, `fix` on `hotfix/`,
  otherwise the branch type.
- Use `.github/pull_request_template.txt` for PRs to the base branch. Include
  the issue key and description.
- In a review thread the author replies `Fixed in <sha>` or explains
  a disagreement, and leaves the thread open. The developer resolves threads
  that `review-pr` may not.
- Never commit or push directly to `dev` or `master`. For regular releases,
  open a PR from `dev` to `master` and tag the approved commit on `master`
  only when authorized. No `release/*` branch is required. Return released
  hotfixes to `dev` through a separate PR.

## Project and build

- Read `.agents/references/build.md` before the first setup, build, test or lint
  in a session, and when git-crypt fails.
- Use `Stepic.xcworkspace` and the `Stepic Develop` scheme by default.
  `Stepic Develop` is never distributed. `Stepic Release` goes only to internal
  TestFlight. `Stepic Production` goes to internal and external TestFlight and
  the App Store.
- Use the Ruby in `.ruby-version` and locked dependencies. Run setup only when
  needed. Inspect unexpected lockfile changes before committing.
- `.gitattributes` lists git-crypt paths. Never bypass its filters, use stubs
  or print protected content. If status or diffs fail, defer edits until you
  can verify the working tree. When required files are locked, report affected
  checks as skipped and continue independent work.
- Give the developer complete, reproducible commands and explain how to obtain
  environment-specific values.
- Lint every changed Swift file. Resolve new warnings and errors. If a file had
  at most 10 violations before, fix those too, in a separate commit, for example
  `style(lint): fix SwiftLint violations in <file>`. You may skip an old
  violation, never a new one, if fixing it makes the code harder to read: report
  the file, the rule and what would become harder. With more than 10, leave the
  old ones and mention the file in the report. Do not touch violations in files
  you do not change. Never disable rules to pass lint or run bulk
  `autocorrect.sh` without explicit approval.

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
   APIs, otherwise UIKit. For a matching Clean Swift module, optionally use
   Generamba with `Rambafile` and `Templates/stepik-module/`. Verify generated
   files and target membership.

- Preserve behavior, analytics, deep links, and module input/output contracts
  unless the task changes them.
- Follow Apple's Human Interface Guidelines, and the App Review Guidelines when
  changing purchases, accounts, or privacy flows.
- Group files by feature and follow local naming. Give substantial types their
  own files, but keep related nested types together, including DataFlow requests
  and responses. Document non-obvious constraints and public contracts.
- Keep Assembly as the composition root for standalone modules and inject
  dependencies there. Keep business logic testable outside views. Extract
  complex or reused rules into services or use cases. Avoid mandatory view
  models, VIPER boilerplate, new global singletons, and redundant protocols.
- Reuse existing networking, authentication, analytics, and persistence services.
  Get agreement before adding dependencies or rewriting infrastructure.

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

- The deprecated `CoreDataHelper.shared.context` runs on the main queue. Prefer
  existing storage abstractions to new dependencies on it:
  `Stepic/Sources/Services/StorageManagers/` for features and
  `PersistenceQueuesService` for queued view events.
- Reuse the existing Core Data stack. Keep managed objects on their context's
  queue and run context work there using `perform`. Across queues pass permanent
  `NSManagedObjectID` values, resolved in the receiving context, or immutable
  `Sendable` snapshots.
- Agree on schema changes and a migration plan before changing persisted data.
  Version schema changes in `Stepic/Legacy/Model/Model.xcdatamodeld` and test
  upgrades from older stores.

## Localization and accessibility

- Add stable keys to the affected target's English and Russian
  `Localizable.strings` files. Keep placeholders consistent. Avoid dynamically
  constructed keys. Leave string catalog migration to a separate task.
- Use semantic controls. Prefer `Button` for actions. Reserve tap gestures for
  interactions requiring details such as location or tap count. Give icon-only
  buttons a localized title, e.g. with `.labelStyle(.iconOnly)`.
- Use Dynamic Type and check affected UI with VoiceOver, larger text,
  dark mode, and resized iPad windows.

## Modularization

- The app consumes `StepikModel` as a local CocoaPod. Its Swift package is for
  standalone development and tests. Never link a library through both managers.
  Leave Swift Package Manager integration and CocoaPods migration to dedicated
  tasks.
- Once a shared local package is configured, prefer one target per independent
  feature. Keep app and Pods adapters and tightly coupled screens in the app.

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
- Match checks to the change. The `implement` skill lists the ones required
  on finished code. Extend existing suites in their local style (XCTest or
  Quick/Nimble, with Mockingjay for network stubs). Prefer Swift Testing for new
  unit suites when the toolchain and test target support it. Use XCTest UI tests
  for critical journeys and interactions unit tests cannot cover.
- For migrated screens check initial state, interaction, cancellation, result
  delivery, navigation, and host integration.
- Review the final diff. Briefly report changes, checks with results, skipped
  checks with reasons, and relevant residual risks and reproduction steps.
