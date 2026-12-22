# CI

GitHub Actions workflows from [`.github/workflows/`](../.github/workflows/) and
their scripts from [`ci/`](../ci/). Jobs run on clean GitHub-hosted runners: `xcode-27`
with Xcode 27.2 for App tests and TestFlight, Ubuntu for the rest. Standard runners
are free for public repositories.

Checks are required for merging, so they must not wait for macOS runners, which are
often unavailable. `StepikModel` tests use Foundation for Linux there. App tests
build the package for iOS.

| Workflow | Starts | Secrets | What it does |
| --- | --- | --- | --- |
| Checks | Every PR, also from forks. Push to `dev` and `master` | None | SwiftLint on changed files, workflow and script checks, Fastlane and CI script tests, `StepikModel` tests |
| App tests | Push to `dev` and `master`, or manually | `trusted-ci` environment | Builds the whole app and runs its tests |
| TestFlight | Manually | `testflight` environment | Delivers a commit to the internal TestFlight group and reports to Slack |
| Build storage cleanup | Weekly, or manually | `trusted-ci` environment | Deletes expired builds and test results |

GitHub shows the manual start and runs the schedule only for workflows that are
already in the default branch, `master`.

## Which code gets secrets

Full builds need the git-crypt key, so PR code never runs them. Do not add
secrets or environments to Checks, and never use `pull_request_target`. A test
in `ci/test/` verifies both.

- App tests accept any commit from a branch of this repository. Before a manual
  start, review the commit and copy its full SHA.
- TestFlight accepts only commits from `dev` and `master`.
- Commits of forks are refused in both cases.

## Tests

SwiftLint fails only on new violations: a changed file must not have more
violations of any rule than before.

App tests run `StepicTests` on the newest iPhone simulator. New tests in this
target need no CI changes. To run others, set `only_testing`, for example
`StepicTests StepicUITests/SceneRoutingTests`. To run them on every push, change
the default in the `Test` step of `app-tests.yml`.

## Delivery to TestFlight

1. Set a new build number, describe what to test in `fastlane/release-notes.txt`
   and merge to `dev` or `master`.
2. Open Actions, TestFlight, Run workflow. Choose the `dev` or `master` branch, enter the full
   SHA, the scheme, and the version and build number of this commit.
3. The first job checks the commit, notes, version and build number without secrets.
4. Check the commit and approve the second job: Review deployments, `testflight`,
   Approve and deploy. It gets the secrets only after that and runs `staging` or
   `candidate`. Before building, the lane checks that App Store Connect does not have
   this build yet.

Deliveries run one at a time. A run that waits for approval also holds the queue,
so reject it if it is not needed. GitHub keeps only the latest waiting run and
cancels the earlier waiting ones.

The delivery does not start without `SLACK_URL`, because its result must reach Slack.

If the lane fails before the upload, run the workflow again. After the upload a
new run stops, because the build number is taken. In this case run
[`distribute_beta`](fastlane.md#beta) on a Mac or increment the build number.

Signing uses a temporary keychain with a random password. The last step deletes
it with the profiles and keys, also after a failure.

## Release to the App Store

Send the build that was tested in TestFlight, do not build it again:

1. In App Store Connect create the version, choose the tested `Stepic Production`
   build and fill in What's New.
2. Check the release options and submit for review.
3. Keep the dSYM of this build, see [Results](#results).

The [`release`](fastlane.md#release) lane can not continue with a build from CI,
because it needs the local files of the build. It also replaces the texts in App
Store Connect with `fastlane/metadata/Stepic/`.

## Results

| Result | Where | Kept for |
| --- | --- | --- |
| Cleaned logs, `StepikModel` test results | Artifacts of the run, **public** | 30 days |
| App tests xcresult and full log | Private storage, release `tests-<run>-<attempt>` | 30 days |
| dSYM, full Xcode log | Private storage, release `build-<scheme>-<version>-<build>-<run>-<attempt>` | 180 days |

The archive and IPA are not kept: the build itself is in App Store Connect. The
dSYM is kept in case the upload to Crashlytics fails. Another build of the same
commit usually can not replace it. If the lane succeeds but the dSYM or the
Xcode log is missing, the run fails although the build is already in TestFlight.

The private storage is a separate private repository. The scripts refuse to use
a public one. Expired releases are deleted by the weekly cleanup.

Keep the dSYM of the version that goes to the App Store: clear "Set as a
pre-release" in its release, and the cleanup will never delete it.

If crashes of a build have no symbols in Crashlytics, upload its dSYM from a Mac
with installed pods and unlocked git-crypt:

```sh
gh release download <tag> --repo <storage-repository> --pattern '*.dSYM.zip.tar.gz' --dir artifacts/download
tar -xzf artifacts/download/*.dSYM.zip.tar.gz -C artifacts/download
Pods/FirebaseCrashlytics/upload-symbols -gsp Stepic/GoogleService-Info.plist -p ios artifacts/download/*.dSYM.zip
```

`ci/sanitize.rb` removes secrets, emails and values of encrypted files from the
public logs. If you add a secret to a workflow, add its name there.

## Setup

Needs admin access to the repository. Run the commands from a Mac with `gh`.

1. Create the private storage repository with a first commit, for example
   `gh repo create <storage-repository> --private --add-readme`.
2. Create a fine-grained token with access only to it and the permission
   Contents: read and write. Note its expiry date.
3. Add a read-only deploy key to the match repository.
4. Create both environments and allow only `dev` and `master` to use them.
   `testflight` also needs an approval before each delivery, here from the person who
   runs the commands:

   ```sh
   reviewer=$(gh api user --jq .id)
   for name in trusted-ci testflight; do
     reviewers='[]'
     if [ "$name" = testflight ]; then reviewers='[{"type": "User", "id": '$reviewer'}]'; fi
     gh api -X PUT "repos/StepicOrg/stepik-ios/environments/$name" --input - <<JSON
   {
     "reviewers": $reviewers,
     "prevent_self_review": false,
     "deployment_branch_policy": {"protected_branches": false, "custom_branch_policies": true}
   }
   JSON
     for branch in dev master; do
       gh api -X POST "repos/StepicOrg/stepik-ios/environments/$name/deployment-branch-policies" -f name="$branch"
     done
   done
   ```

   The first request replaces all rules of an existing environment, so always send
   the reviewers too.

5. Add the secrets to the environments, never to the repository. `gh` asks for the
   value: `gh secret set <NAME> --env <environment>`. For files use
   `gh secret set <NAME> --env <environment> < <file>`.

   | Secret | Environments | Value |
   | --- | --- | --- |
   | `GIT_CRYPT_KEY` | both | `git-crypt export-key /dev/stdout \| base64` |
   | `BUILD_STORAGE_REPOSITORY` | both | `owner/name` of the private storage |
   | `BUILD_STORAGE_TOKEN` | both | Token from step 2 |
   | `MATCH_GIT_URL` | `testflight` | `git@github.com:owner/name.git`, without SSH host aliases |
   | `MATCH_GIT_PRIVATE_KEY` | `testflight` | Private deploy key from step 3 |
   | `MATCH_PASSWORD` | `testflight` | Match password |
   | `APPSTORE_KEY_ID`, `APPSTORE_ISSUER_ID` | `testflight` | App Store Connect API key |
   | `APPSTORE_KEY` | `testflight` | Contents of the `.p8` file |
   | `TESTFLIGHT_GROUP` | `testflight` | Exact name of the internal group |
   | `SLACK_URL` | `testflight` | [Incoming webhook](fastlane.md#slack-messages) |

6. Require Checks in `dev` and `master`, in each branch only after the workflows are
   merged into it. PRs from branches without the workflows can not be merged after that:

   ```sh
   for branch in dev master; do
     gh api -X PATCH "repos/StepicOrg/stepik-ios/branches/$branch/protection/required_status_checks" \
       -F strict=true -f 'contexts[]=Lint' -f 'contexts[]=Configuration' -f 'contexts[]=StepikModel tests'
   done
   ```

This works for one engineer: PRs need passed checks but no approval from another
person, and the reviewer of `testflight` can approve their own deliveries.
`trusted-ci` has no reviewers, so App tests start without waiting. With a second
engineer, add them to the reviewers of `testflight`, forbid self-review there and
require an approval in the branch protection.

## Changing the Xcode version

Change `DEVELOPER_DIR` and `runs-on` of the macOS jobs in all workflows together. The version must
be in the [runner image](https://github.com/actions/runner-images) and support the
deployment target of the project.

## Updating pods

CI installs pods from a fixed commit of the CocoaPods specs repository and fails if
`Podfile.lock` does not match it. After a pod update that needs newer specs, set
`specs_commit` in `ci/install_pods.sh` to the commit that was used for the update:

```sh
git -C ~/.cocoapods/repos/cocoapods rev-parse HEAD
```

If only the checksums of unchanged pods differ, compare the specs before updating
the file: the code of the pod may have changed.

## Running the script tests

```sh
for file in ci/test/*_test.rb; do bundle exec ruby "$file"; done
```
