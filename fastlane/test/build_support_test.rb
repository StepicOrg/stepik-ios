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

  def test_plan_rejects_identifier_collisions
    set_bundle_id("StepicWidgetExtension", plan.app_bundle_id)
    assert_match(/must start with/, assert_raises(BuildSupport::Error) { plan }.message)

    set_bundle_id("StepicWidgetExtension", plan_id = "com.AlexKarpov.Stepic.StickerPackExtension")
    assert_match(/share a bundle identifier.*#{plan_id}/, assert_raises(BuildSupport::Error) { plan }.message)
  end

  def test_manifest_is_reused_for_same_sources
    manifest = recorded_manifest
    assert manifest.reusable?("source")
    refute manifest.reusable?("other")
    manifest.ensure_replaceable!
    manifest.step("upload") { nil }
    assert_raises(BuildSupport::Error) { manifest.ensure_replaceable! }
  end

  def test_manifest_rejects_damaged_files
    damage = {
      "ipa" => ->(path) { File.write(path, "damaged") },
      "dsym" => ->(path) { File.write(path, "") },
      "archive" => ->(path) { FileUtils.rm_rf(Dir[File.join(path, "Products/Applications/*.app/PlugIns/*")].first) },
    }
    damage.each do |name, action|
      manifest = recorded_manifest
      assert manifest.reusable?("source")
      action.call(manifest.file(name))
      refute manifest.reusable?("source"), name
    end
  end

  def test_build_without_symbols_or_extensions_is_not_recorded
    files = build_files
    FileUtils.rm_f(files["dsym"])
    Dir.chdir(@root) { system("zip", "-q", files["dsym"], "Stepic/Info-Production.plist") }
    assert_match(/no symbols/, assert_raises(BuildSupport::Error) { record(files) }.message)

    files = build_files
    FileUtils.rm_rf(Dir[File.join(files["archive"], "dSYMs/*")])
    assert_match(/no symbols/, assert_raises(BuildSupport::Error) { record(files) }.message)

    files = build_files
    FileUtils.rm_rf(File.join(files["archive"], "Products/Applications/Stepic.app/PlugIns/2.appex"))
    assert_match(/incomplete.*StepicWidget/, assert_raises(BuildSupport::Error) { record(files) }.message)
  end

  def test_step_with_lost_response_is_not_repeated
    calls = 0
    send_and_lose_response = lambda do
      calls += 1
      raise "timeout"
    end
    manifest = recorded_manifest
    assert_raises(RuntimeError) { manifest.step("upload", &send_and_lose_response) }

    manifest = BuildSupport::Manifest.new(manifest.directory)
    error = assert_raises(BuildSupport::Error) { manifest.step("upload", confirm: -> { false }, &send_and_lose_response) }
    assert_match(/unknown/, error.message)
    refute manifest.step("upload", confirm: -> { true }, &send_and_lose_response)
    refute manifest.step("upload", &send_and_lose_response)
    assert_equal 1, calls
  end

  def test_interrupted_upload_with_failed_processing_stops
    %w[FAILED INVALID].each do |state|
      manifest = recorded_manifest
      assert_raises(RuntimeError) { manifest.step("upload") { raise "timeout" } }
      2.times do
        error = assert_raises(BuildSupport::Error) do
          manifest.step("upload", confirm: -> { BuildSupport.accepted_build?(plan, [state]) }) { flunk "uploaded again" }
        end
        assert_match(/#{state}.*increment the build number/, error.message)
      end
    end
  end

  def test_accepted_build_states
    assert BuildSupport.accepted_build?(plan, ["VALID"])
    assert BuildSupport.accepted_build?(plan, ["PROCESSING"])
    refute BuildSupport.accepted_build?(plan, [])
    refute BuildSupport.accepted_build?(plan, [nil])
  end

  def test_unfinished_step_follows_explicit_answer
    calls = 0
    %w[retry done].each do |answer|
      manifest = recorded_manifest
      assert_raises(RuntimeError) { manifest.step("upload") { raise "timeout" } }
      manifest.step("upload", unfinished: answer) { calls += 1 }
      refute manifest.step("upload") { calls += 1 }
    end
    assert_equal 1, calls
    assert_raises(BuildSupport::Error) { recorded_manifest.step("upload", unfinished: "yes") { nil } }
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

  def test_build_with_overrides_is_not_reused_without_them
    commit_sources
    override = { "GYM_XCARGS" => "IPHONEOS_DEPLOYMENT_TARGET=15.0" }
    # Build results are ignored by Git in the repository.
    File.write(File.join(@root, ".git/info/exclude"), "out\n")
    manifest = record(build_files, source: BuildSupport.source_digest(@root, override))

    assert manifest.reusable?(BuildSupport.source_digest(@root, override))
    refute manifest.reusable?(BuildSupport.source_digest(@root, {}))
    manifest.ensure_replaceable!

    assert_raises(RuntimeError) { manifest.step("upload") { raise "timeout" } }
    assert_match(/build settings/, assert_raises(BuildSupport::Error) { manifest.ensure_replaceable! }.message)
  end

  def test_source_digest_covers_xcconfig_contents
    commit_sources
    config = File.join(@root, ".git/override.xcconfig")
    env = { "XCODE_XCCONFIG_FILE" => config }
    File.write(config, "A = 1")
    before = BuildSupport.source_digest(@root, env)
    File.write(config, "A = 2")
    refute_equal before, BuildSupport.source_digest(@root, env)
    assert_equal BuildSupport.source_digest(@root, {}), BuildSupport.source_digest(@root, "GYM_XCARGS" => "", "HOME" => "/")
  end

  def test_source_digest_ignores_store_texts
    FileUtils.mkdir_p(File.join(@root, "fastlane/metadata"))
    commit_sources
    before = BuildSupport.source_digest(@root)
    File.write(File.join(@root, "fastlane/metadata/notes.txt"), "text")
    assert_equal before, BuildSupport.source_digest(@root)
    File.write(File.join(@root, "new.swift"), "code")
    refute_equal before, BuildSupport.source_digest(@root)
  end

  private

  def set_bundle_id(target, identifier)
    project = Xcodeproj::Project.open(@project)
    BuildSupport.build_configuration(project, target, "Production Release").build_settings["PRODUCT_BUNDLE_IDENTIFIER"] = identifier
    project.save
  end

  def commit_sources
    system("git", "-C", @root, "init", "-q")
    system("git", "-C", @root, "add", "-A")
    system("git", "-C", @root, "-c", "user.name=t", "-c", "user.email=t@example.com", "-c", "commit.gpgsign=false",
           "-c", "core.hooksPath=/dev/null", "commit", "-qm", "init")
  end

  # Smallest set of build results that passes validation.
  def build_files
    directory = File.join(@root, "out")
    FileUtils.rm_rf(directory)
    archive = File.join(directory, "a.xcarchive")
    app = File.join(archive, "Products/Applications/Stepic.app")
    bundles = [app, File.join(app, "PlugIns/1.appex"), File.join(app, "PlugIns/2.appex")]
    bundles.zip(plan.bundle_ids.values) do |bundle, identifier|
      FileUtils.mkdir_p(bundle)
      File.write(File.join(bundle, "run"), "code")
      info = { "CFBundleIdentifier" => identifier, "CFBundleExecutable" => "run" }
      Xcodeproj::Plist.write_to_path(info, File.join(bundle, "Info.plist"))
    end
    symbols = File.join(archive, "dSYMs/Stepic.app.dSYM/Contents/Resources/DWARF")
    FileUtils.mkdir_p(symbols)
    File.write(File.join(symbols, "Stepic"), "symbols")

    files = { "ipa" => File.join(directory, "a.ipa"), "dsym" => File.join(directory, "a.dSYM.zip"), "archive" => archive }
    File.write(files["ipa"], "data")
    Dir.chdir(File.join(archive, "dSYMs")) { system("zip", "-qr", files["dsym"], "Stepic.app.dSYM") }
    files
  end

  def record(files, source: "source")
    BuildSupport::Manifest.new(File.join(@root, "out")).tap do |manifest|
      manifest.record_build(plan: plan, export_method: "app-store", source: source, commit: "abc", files: files,
                            toolchain: "1")
    end
  end

  def recorded_manifest
    record(build_files)
  end

  def assert_restored
    assert_equal @original, File.binread(@pbxproj)
    assert_empty Dir[File.join(@project, "*fastlane*")]
  end
end
