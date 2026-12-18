require "minitest/autorun"
require_relative "../lib/build_support"

# Run from the repository root: bundle exec ruby fastlane/test/build_support_test.rb
class BuildSupportTest < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)
  TARGETS = %w[Stepic StickerPackExtension StepicWidgetExtension].freeze
  SCHEMES = { "Stepic Production" => TARGETS, "Stepic Release" => TARGETS }.freeze
  CONFIGURATIONS = { "Stepic Production" => "Production Release", "Stepic Release" => "Release Release" }.freeze

  def setup
    @root = Dir.mktmpdir
    @project = File.join(@root, "Stepic.xcodeproj")
    @pbxproj = File.join(@project, "project.pbxproj")
    FileUtils.mkdir_p(@project)
    FileUtils.cp(File.join(ROOT, "Stepic.xcodeproj/project.pbxproj"), @project)
    %w[Stepic StickerPackExtension StepicWidget].each do |folder|
      FileUtils.mkdir_p(File.join(@root, folder))
      FileUtils.cp(Dir[File.join(ROOT, folder, "Info-*.plist")], File.join(@root, folder))
    end
    @original = File.binread(@pbxproj)
    @patch = BuildSupport::ProjectPatch.new(@project)
  end

  def teardown
    FileUtils.rm_rf(@root)
  end

  def plan(scheme = "Stepic Production")
    BuildSupport::Plan.new(project_path: @project, scheme: scheme, schemes: SCHEMES, configurations: CONFIGURATIONS)
  end

  def settings(target, configuration)
    BuildSupport.build_configuration(Xcodeproj::Project.open(@project), target, configuration).build_settings
  end

  def apply(&block)
    profiles = TARGETS.to_h { |target| [target, "profile #{target}"] }
    @patch.apply(configuration: "Production Release", profiles: profiles, team_id: "TEAM", beta_target: "Stepic", &block)
  end

  def set_plist(folder, key, value)
    path = File.join(@root, folder, "Info-Production.plist")
    plist = Xcodeproj::Plist.read_from_path(path)
    Xcodeproj::Plist.write_to_path(plist.merge(key => value), path)
  end

  def test_plan_reads_identifiers_and_versions
    assert_equal TARGETS, plan.bundle_ids.keys
    assert plan.bundle_ids.values.drop(1).all? { |id| id.start_with?("#{plan.app_bundle_id}.") }
    plan.validate_app_store_version!
  end

  def test_plan_rejects_bad_input
    assert_match(/Missing scheme/, assert_raises(BuildSupport::Error) { plan(nil) }.message)
    assert_match(/Unknown scheme/, assert_raises(BuildSupport::Error) { plan("Stepic") }.message)
    assert_raises(BuildSupport::Error) { plan("Stepic Release").validate_app_store_version! }
  end

  def test_plan_rejects_version_mismatch
    set_plist("StepicWidget", "CFBundleVersion", "1")
    assert_match(/CFBundleVersion differs/, assert_raises(BuildSupport::Error) { plan }.message)
  end

  def test_profiles_require_every_target
    mapping = plan.bundle_ids.values.to_h { |id| [id, "match #{id}"] }
    assert_equal TARGETS, plan.profiles_by_target(mapping).keys
    mapping.delete(plan.bundle_ids["StepicWidgetExtension"])
    assert_raises(BuildSupport::Error) { plan.profiles_by_target(mapping) }
  end

  def test_patch_changes_only_selected_configuration_and_restores
    other = settings("Stepic", "Release Release")
    apply do
      TARGETS.each do |target|
        current = settings(target, "Production Release")
        assert_equal "Manual", current["CODE_SIGN_STYLE"]
        assert_equal "profile #{target}", current["PROVISIONING_PROFILE_SPECIFIER"]
        assert_empty current.keys.grep(/CODE_SIGN_IDENTITY\[/)
      end
      assert_equal "PRODUCTION BETA_PROFILE", settings("Stepic", "Production Release")["SWIFT_ACTIVE_COMPILATION_CONDITIONS"]
      assert_equal other, settings("Stepic", "Release Release")
    end
    assert_restored
  end

  def test_patch_restores_after_exception
    assert_raises(RuntimeError) { apply { raise "build failed" } }
    assert_restored
  end

  def test_patch_recovers_after_killed_process
    pid = fork { apply { Process.kill("KILL", Process.pid) } }
    Process.wait(pid)
    refute_equal @original, File.binread(@pbxproj)

    assert @patch.recover
    assert_restored
    refute @patch.recover
  end

  def test_patch_keeps_edits_made_after_killed_process
    Process.wait(fork { apply { Process.kill("KILL", Process.pid) } })
    File.write(@pbxproj, "// edit\n", mode: "a")
    edited = File.binread(@pbxproj)

    assert_raises(BuildSupport::Error) { @patch.recover }
    assert_equal edited, File.binread(@pbxproj)
  end

  def test_manifest_reuse_and_steps
    directory = BuildSupport::Manifest.directory(@root, plan, "app-store")
    manifest = recorded_manifest(directory)
    assert manifest.reusable?("source")
    refute manifest.reusable?("other")
    manifest.ensure_replaceable!

    assert_raises(RuntimeError) { manifest.step("upload") { raise "network" } }
    manifest = BuildSupport::Manifest.new(directory)
    states = []
    2.times { manifest.step("upload") { |interrupted| states << interrupted } }
    assert_equal [true], states
    assert_raises(BuildSupport::Error) { manifest.ensure_replaceable! }

    File.write(manifest.file("ipa"), "damaged")
    refute BuildSupport::Manifest.new(directory).reusable?("source")
  end

  def test_manifest_requires_all_files
    manifest = BuildSupport::Manifest.new(File.join(@root, "out"))
    error = assert_raises(BuildSupport::Error) do
      manifest.record_build(plan: plan, export_method: "app-store", source: "source", commit: "abc",
                            files: { "ipa" => nil }, toolchain: "1")
    end
    assert_match(/ipa/, error.message)
  end

  def test_require_env_lists_missing_names
    error = assert_raises(BuildSupport::Error) { BuildSupport.require_env!(%w[A B C], "A" => "1", "B" => " ") }
    assert_match(/B, C/, error.message)
  end

  def test_source_digest_ignores_store_texts
    system("git", "-C", @root, "init", "-q")
    FileUtils.mkdir_p(File.join(@root, "fastlane/metadata"))
    system("git", "-C", @root, "add", "-A")
    system("git", "-C", @root, "-c", "user.name=t", "-c", "user.email=t@example.com", "-c", "commit.gpgsign=false",
           "-c", "core.hooksPath=/dev/null", "commit", "-qm", "init")
    before = BuildSupport.source_digest(@root)
    File.write(File.join(@root, "fastlane/metadata/notes.txt"), "text")
    assert_equal before, BuildSupport.source_digest(@root)
    File.write(File.join(@root, "new.swift"), "code")
    refute_equal before, BuildSupport.source_digest(@root)
  end

  private

  def recorded_manifest(directory)
    FileUtils.mkdir_p(directory)
    files = { "ipa" => "a.ipa", "dsym" => "a.dSYM.zip", "archive" => "a.xcarchive" }
            .transform_values { |name| File.join(directory, name) }
    files.each_value { |path| File.write(path, "data") }
    BuildSupport::Manifest.new(directory).tap do |manifest|
      manifest.record_build(plan: plan, export_method: "app-store", source: "source", commit: "abc", files: files,
                            toolchain: "1")
    end
  end

  def assert_restored
    assert_equal @original, File.binread(@pbxproj)
    assert_empty Dir[File.join(@project, "*fastlane*")]
  end
end
