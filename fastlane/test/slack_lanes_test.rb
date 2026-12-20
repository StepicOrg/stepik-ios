require "fastlane"
require "minitest/autorun"
require "tmpdir"
require_relative "../lib/build_support"
require_relative "../lib/slack_notifier"

# Runs the real lanes with App Store Connect, the build, uploads and Slack
# replaced, and checks the Slack messages:
# bundle exec ruby fastlane/test/slack_lanes_test.rb
class SlackLanesTest < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)
  COMMIT = "0123456789abcdef".freeze
  WEBHOOK = "https://hooks.slack.com/services/secret".freeze
  ENVIRONMENT = {
    "APPSTORE_KEY_ID" => "id",
    "APPSTORE_ISSUER_ID" => "issuer",
    "APPSTORE_KEY_FILEPATH" => "Gemfile",
    "TESTFLIGHT_GROUP" => "Internal",
    "TESTFLIGHT_EXTERNAL_GROUP" => "External",
    "SLACK_URL" => WEBHOOK,
    "GITHUB_SERVER_URL" => "https://github.com",
    "GITHUB_REPOSITORY" => "StepicOrg/stepik-ios",
    "GITHUB_RUN_ID" => "12",
    "CI" => nil,
    "GITHUB_ACTION" => nil,
    "GITHUB_ACTIONS" => nil,
    "JENKINS_HOME" => nil,
  }.freeze

  Group = Struct.new(:name, :is_internal_group, :has_access_to_all_builds, :fetch_builds)
  Detail = Struct.new(:internal_build_state, :external_build_state)
  Localization = Struct.new(:whats_new)

  def setup
    @directory = Dir.mktmpdir
    File.write(File.join(@directory, "app.ipa"), "ipa")
    @messages = []
    @uploads = []
    @raised = {}
    @external_state = "WAITING_FOR_BETA_REVIEW"
    @known_builds = true
    @occupied = false
    @overrides = {}
    @built = false
  end

  def teardown
    FileUtils.rm_rf(@directory)
  end

  def test_beta_separates_uploaded_and_available_builds
    run_lane("candidate")

    assert_equal [:testflight], @uploads
    assert_equal 2, @messages.size
    assert_match(/uploaded to App Store Connect, not available to testers yet/, @messages[0])
    assert_match(/available to internal testers in TestFlight/, @messages[1])
    @messages.each do |message|
      assert_match(/Version: \S+ \(\d+\)/, message)
      assert_includes message, "Environment: Stepic Production, stepik.org"
      assert_includes message, "Commit: #{COMMIT}"
      assert_includes message, "Workflow: https://github.com/StepicOrg/stepik-ios/actions/runs/12"
      refute_match(/<!|@/, message)
    end
  end

  def test_repeated_lanes_do_not_repeat_messages
    run_lane("candidate")
    run_lane("candidate")
    run_lane("distribute_beta", uploaded_options)

    assert_equal [:testflight], @uploads
    assert_equal 2, @messages.size
  end

  def test_refused_deliveries_stop_before_the_build
    assert_refused(/Only Stepic Release and Stepic Production/, "beta", scheme: "Stepic Develop")

    ENVIRONMENT.keys.grep(/APPSTORE|TESTFLIGHT_GROUP/).each do |name|
      @overrides = { name => "" }
      assert_refused(/Missing environment variables: #{name}/, "staging")
    end
    @overrides = { "APPSTORE_KEY_FILEPATH" => "missing.p8" }
    assert_refused(/APPSTORE_KEY_FILEPATH points to a missing file/, "staging")

    @overrides = {}
    @notes_path = File.join(@directory, "notes.txt")
    File.write(@notes_path, " \n")
    assert_refused(/has no text/, "staging")

    @notes_path = nil
    @occupied = true
    %w[staging candidate release].each { |lane| assert_refused(/is already in App Store Connect/, lane) }
  end

  def test_webhook_failure_does_not_change_the_result
    @raised[:slack] = SlackNotifier::Rejected.new("HTTP 404")
    run_lane("candidate")
    run_lane("release")

    assert_equal [:testflight, :metadata], @uploads
    assert_empty @messages
  end

  def test_upload_failure_has_no_raw_error
    @raised[:testflight] = RuntimeError.new("token=secret /Users/person <!channel>")
    error = assert_raises(RuntimeError) { run_lane("candidate") }

    assert_match(/token=secret/, error.message)
    assert_equal 1, @messages.size
    assert_match(/Failed at: upload/, @messages[0])
    assert_match(/upload is not confirmed/, @messages[0])
    refute_match(/secret|person|channel/, @messages[0])
  end

  def test_webhook_failure_keeps_the_original_error
    @raised[:testflight] = RuntimeError.new("original")
    @raised[:slack] = RuntimeError.new("slack")
    assert_equal "original", assert_raises(RuntimeError) { run_lane("candidate") }.message
  end

  def test_build_failure_is_reported_once
    @raised[:build] = RuntimeError.new("xcodebuild output")
    2.times { assert_raises(RuntimeError) { run_lane("candidate") } }

    assert_empty @uploads
    assert_equal 1, @messages.size
    assert_match(/Failed at: build and signing/, @messages[0])
    assert_match(/nothing was uploaded in this run/, @messages[0])
    assert_includes @messages[0], "Environment: Stepic Production, stepik.org"
    refute_match(/xcodebuild/, @messages[0])
  end

  def test_distribution_failure_keeps_the_uploaded_status
    @raised[:processing] = RuntimeError.new("timeout")
    assert_raises(RuntimeError) { run_lane("candidate") }

    assert_equal 2, @messages.size
    assert_match(/Failed at: TestFlight distribution/, @messages[1])
    assert_match(/uploaded to App Store Connect, availability to testers is not confirmed/, @messages[1])
  end

  def test_release_reports_upload_and_submission
    run_lane("release")
    run_lane("release", should_submit: true)

    assert_equal [:binary, :metadata, :metadata], @uploads
    assert_equal 3, @messages.size
    assert_match(/not available to testers yet/, @messages[0])
    assert_match(/not submitted for App Review/, @messages[1])
    assert_match(/Delivery: submitted for App Review/, @messages[2])
  end

  def test_external_reports_review_and_availability
    run_lane("external", uploaded_options)
    @external_state = "IN_BETA_TESTING"
    run_lane("external", uploaded_options)

    assert_equal 2, @messages.size
    assert_match(/not available to external testers yet/, @messages[0])
    assert_match(/Delivery: available to external testers/, @messages[1])
  end

  def test_failed_lookups_of_different_builds_are_separate
    @known_builds = false
    %w[distribute_beta external].each do |lane|
      @messages.clear
      %w[100 101 101].each do |number|
        assert_raises(FastlaneCore::Interface::FastlaneError) { run_lane(lane, version: "1.0", build: number) }
      end

      assert_equal 2, @messages.size
      assert_includes @messages[0], "Version: 1.0 (100)"
      assert_includes @messages[1], "Version: 1.0 (101)"
      @messages.each { |message| assert_includes message, "Commit: unknown" }
    end
  end

  def test_failed_tests_are_reported_without_fastlane_message
    @raised[:scan] = RuntimeError.new("output")
    assert_raises(RuntimeError) { run_lane("test", scheme: "Stepic Develop") }

    assert_equal true, @scan_options[:skip_slack]
    assert_equal 1, @messages.size
    assert_match(/Failed at: tests/, @messages[0])
    assert_match(/Environment: Stepic Develop/, @messages[0])
    refute_match(/Version|Delivery|output/, @messages[0])
  end

  private

  def assert_refused(message, lane, options = {})
    error = assert_raises(FastlaneCore::Interface::FastlaneError) { run_lane(lane, options) }
    assert_match(message, error.message)
    refute @built, "#{lane} started the build"
    assert_empty @uploads
  end

  def uploaded_options
    { version: plan.version, build: plan.build_number }
  end

  def plan
    @plan ||= BuildSupport::Plan.new(
      project_path: File.join(ROOT, "Stepic.xcodeproj"),
      scheme: "Stepic Production",
      schemes: { "Stepic Production" => %w[Stepic StickerPackExtension StepicWidgetExtension] },
      configurations: { "Stepic Production" => "Production Release" },
    )
  end

  def fail_at(name)
    raise @raised[name] if @raised[name]
  end

  def start_build
    @built = true
    fail_at(:build)
    true
  end

  def upload(name)
    fail_at(name)
    @uploads << name
  end

  # Keeps the recorded steps between the runs, like artifacts/ does.
  def manifest
    path = File.join(@directory, "manifest.json")
    unless File.exist?(path)
      data = { "scheme" => plan.scheme, "version" => plan.version, "build_number" => plan.build_number, "commit" => COMMIT }
      File.write(path, JSON.generate(data))
    end
    BuildSupport::Manifest.new(@directory).tap do |result|
      test = self
      result.define_singleton_method(:reusable?) { |*| test.send(:start_build) }
      result.define_singleton_method(:file) { |_| File.join(directory, "app.ipa") }
    end
  end

  def notifier(**options)
    test = self
    messages = @messages
    SlackNotifier.allocate.tap do |result|
      result.send(:initialize, **options, history: File.join(@directory, "history.json"))
      result.define_singleton_method(:post) do |_, body|
        test.send(:fail_at, :slack)
        messages << body[:attachments][0][:text]
      end
    end
  end

  def build
    detail = Detail.new("IN_BETA_TESTING", @external_state)
    notes = BuildSupport.read_release_notes("release-notes.txt")
    Struct.new(:id, :app_version, :version, :processing_state, :build_beta_detail, :get_beta_build_localizations) do
      def add_beta_groups(**) = nil
      def post_beta_app_review_submission = nil
    end.new("1", plan.version, plan.build_number, "VALID", detail, [Localization.new(notes)])
  end

  def run_lane(lane, options = {})
    with_environment do
      Dir.chdir(ROOT) do
        Fastlane.load_actions
        fastfile = Fastlane::FastFile.new("fastlane/Fastfile")
        current = manifest
        # distribute_beta and external require an uploaded build
        listed = @occupied || (options.key?(:build) && @known_builds) ? [Struct.new(:processing_state).new("VALID")] : []
        groups = [Group.new("Internal", true, true, []), Group.new("External", false, false, [])]
        app = Struct.new(:id, :get_beta_groups).new("1", groups)
        body = { "data" => { "attributes" => { "buildAudienceType" => "APP_STORE_ELIGIBLE" } } }
        actions = Fastlane::Actions
        read_notes = BuildSupport.method(:read_release_notes)

        replacing_all(
          [BuildSupport::Manifest, :new, ->(*) { current }],
          [BuildSupport::Manifest, :uploaded, ->(*) { current }],
          [BuildSupport, :validate_ipa!, ->(*) {}],
          [BuildSupport, :read_release_notes, ->(path) { read_notes.call(@notes_path || path) }],
          [SlackNotifier, :new, ->(**arguments) { notifier(**arguments) }],
          [Spaceship::ConnectAPI::App, :find, ->(*) { app }],
          [Spaceship::ConnectAPI::Build, :all, ->(**) { listed }],
          [Spaceship::ConnectAPI::Build, :get, ->(**) { build }],
          [Spaceship::ConnectAPI, :get_build, ->(**) { Struct.new(:body).new(body) }],
          [FastlaneCore::BuildWatcher, :wait_for_build_processing_to_be_complete, ->(**) { fail_at(:processing) || build }],
          [actions::AppStoreConnectApiKeyAction, :run, ->(_) {}],
          [actions::CleanBuildArtifactsAction, :run, ->(_) {}],
          [actions::ClearDerivedDataAction, :run, ->(_) {}],
          [actions::CocoapodsAction, :run, ->(_) {}],
          [actions::ScanAction, :run, ->(arguments) { (@scan_options = arguments) && fail_at(:scan) }],
          [actions::DeliverAction, :run, ->(arguments) { upload(arguments[:skip_binary_upload] ? :metadata : :binary) }],
          [actions::UploadToTestflightAction, :run, ->(arguments) { upload(:testflight) unless arguments[:distribute_only] }],
        ) do
          Dir.chdir("fastlane") { fastfile.runner.execute(lane, "ios", options) }
        end
      end
    end
  end

  # Replaces singleton methods for the block and then restores them.
  def replacing_all(*replacements)
    originals = replacements.map { |object, name, _| [object, name, object.method(name)] }
    replacements.each do |object, name, body|
      object.define_singleton_method(name) { |*args, **options, &_| body.call(*args, **options) }
    end
    yield
  ensure
    originals&.each { |object, name, original| object.define_singleton_method(name, original) }
  end

  def with_environment
    previous = ENVIRONMENT.keys.to_h { |key| [key, ENV[key]] }
    ENVIRONMENT.merge(@overrides).each { |key, value| ENV[key] = value }
    yield
  ensure
    previous.each { |key, value| ENV[key] = value }
  end
end
