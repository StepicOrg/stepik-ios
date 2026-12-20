require "fastlane"
require "minitest/autorun"
require "open3"
require "tmpdir"

# Runs the real release lane with App Store Connect, the build and uploads replaced:
# bundle exec ruby fastlane/test/release_lane_test.rb
class ReleaseLaneTest < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)
  ENVIRONMENT = {
    "APPSTORE_KEY_ID" => "id",
    "APPSTORE_ISSUER_ID" => "issuer",
    "APPSTORE_KEY_FILEPATH" => "Gemfile",
    "SLACK_URL" => "",
    "CI" => nil,
    "GITHUB_ACTION" => nil,
    "GITHUB_ACTIONS" => nil,
    "JENKINS_HOME" => nil,
  }.freeze

  def test_valid_ipa_is_uploaded
    assert_equal [:binary, :metadata], release
  end

  def test_invalid_ipa_is_not_uploaded
    assert_match(/ITSAppUsesNonExemptEncryption/, rejected_release("ITSAppUsesNonExemptEncryption" => true))
    assert_match(/CFBundleVersion/, rejected_release("CFBundleVersion" => "0"))
    assert_match(/CFBundleIdentifier/, rejected_release("CFBundleIdentifier" => "other"))
    assert_match(/FLEX/, rejected_release({}, "Frameworks/FLEX.framework/FLEX"))
  end

  private

  def rejected_release(info, *files)
    @uploads = []
    error = assert_raises(FastlaneCore::Interface::FastlaneError) { release(info, *files) }
    assert_empty @uploads
    error.message
  end

  def release(info = {}, *files)
    @uploads = []
    uploads = @uploads
    Dir.mktmpdir do |dir|
      with_environment do
        Dir.chdir(ROOT) do
          Fastlane.load_actions
          fastfile = Fastlane::FastFile.new("fastlane/Fastfile")
          plan = BuildSupport::Plan.new(
            project_path: "Stepic.xcodeproj",
            scheme: "Stepic Production",
            schemes: { "Stepic Production" => %w[Stepic StickerPackExtension StepicWidgetExtension] },
            configurations: { "Stepic Production" => "Production Release" },
          )
          write_ipa(dir, plan, info, files)
          manifest = BuildSupport::Manifest.new(dir)
          manifest.define_singleton_method(:reusable?) { |*, **| true }
          manifest.define_singleton_method(:file) { |_| File.join(dir, "app.ipa") }
          deliver = lambda do |options|
            uploads << (options[:skip_binary_upload] ? :metadata : :binary)
          end
          app = Struct.new(:id).new("1")

          replacing_all(
            [BuildSupport::Manifest, :new, ->(*) { manifest }],
            [Spaceship::ConnectAPI::App, :find, ->(*) { app }],
            [Spaceship::ConnectAPI::Build, :all, ->(**) { [] }],
            [Fastlane::Actions::AppStoreConnectApiKeyAction, :run, ->(_) {}],
            [Fastlane::Actions::CleanBuildArtifactsAction, :run, ->(_) {}],
            [Fastlane::Actions::DeliverAction, :run, deliver],
          ) do
            Dir.chdir("fastlane") { fastfile.runner.execute("release", "ios", {}) }
          end
        end
      end
    end
    uploads
  end

  def write_ipa(dir, plan, info, files)
    app = File.join(dir, "Payload/Stepic.app")
    FileUtils.mkdir_p(app)
    contents = {
      "CFBundleIdentifier" => plan.app_bundle_id,
      "CFBundleShortVersionString" => plan.version,
      "CFBundleVersion" => plan.build_number,
      "ITSAppUsesNonExemptEncryption" => false,
    }
    Xcodeproj::Plist.write_to_path(contents.merge(info), File.join(app, "Info.plist"))
    files.each do |file|
      FileUtils.mkdir_p(File.dirname(File.join(app, file)))
      File.write(File.join(app, file), "binary")
    end
    _, status = Open3.capture2e("zip", "-qr", "app.ipa", "Payload", chdir: dir)
    assert status.success?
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
    ENVIRONMENT.each { |key, value| ENV[key] = value }
    yield
  ensure
    previous.each { |key, value| ENV[key] = value }
  end
end
