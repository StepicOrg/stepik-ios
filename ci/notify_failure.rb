require_relative "../fastlane/lib/slack_notifier"

# Reports a failure that the lane could not report itself: before it started,
# after it finished or when the job was cancelled.
#   ruby ci/notify_failure.rb "Stepic Release" 1.221 450 <sha>
scheme, version, build, commit = ARGV
SlackNotifier.new(
  history: File.join(ENV.fetch("RUNNER_TEMP"), "slack-history.json"),
  warning: ->(text) { puts text },
).notify(
  key: ["workflow", ENV["GITHUB_RUN_ID"], ENV["GITHUB_RUN_ATTEMPT"]],
  title: "iOS delivery workflow failed, see the log",
  success: false,
  fields: {
    "Version" => "#{version} (#{build})",
    "Environment" => scheme,
    "Commit" => commit,
    "Delivery" => "not confirmed by the workflow, check earlier messages and App Store Connect",
    "Workflow" => SlackNotifier.workflow_url,
  },
)
