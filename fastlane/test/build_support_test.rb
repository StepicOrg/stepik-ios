require "minitest/autorun"
require_relative "../lib/build_support"

# Run from the repository root: bundle exec ruby fastlane/test/build_support_test.rb
class BuildSupportTest < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)
  TARGETS = %w[Stepic StickerPackExtension StepicWidgetExtension].freeze
  SCHEMES = ["Stepic Production", "Stepic Release", "Stepic Develop"].to_h { |scheme| [scheme, TARGETS] }.freeze
  CONFIGURATIONS = {
    "Stepic Production" => "Production Release",
    "Stepic Release" => "Release Release",
    "Stepic Develop" => "Develop Release",
  }.freeze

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
    @patch.apply(configuration: "Production Release", profiles: profiles, team_id: "TEAM", &block)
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
    plan("Stepic Release").validate_app_store_version!
  end

  def test_plan_rejects_bad_input
    assert_match(/Missing scheme/, assert_raises(BuildSupport::Error) { plan(nil) }.message)
    assert_match(/Unknown scheme/, assert_raises(BuildSupport::Error) { plan("Stepic") }.message)
    assert_raises(BuildSupport::Error) { plan("Stepic Develop").validate_app_store_version! }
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
      assert_equal "PRODUCTION", settings("Stepic", "Production Release")["SWIFT_ACTIVE_COMPILATION_CONDITIONS"]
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

  def test_release_notes_must_not_be_empty_or_cut
    path = File.join(@root, "notes.txt")
    assert_match(/not found/, assert_raises(BuildSupport::Error) { BuildSupport.read_release_notes(path) }.message)
    ["", " \n\t\n", "\uFEFF\n"].each do |content|
      File.write(path, content)
      assert_match(/has no text/, assert_raises(BuildSupport::Error) { BuildSupport.read_release_notes(path) }.message)
    end
    File.write(path, "я" * 2001)
    assert_match(/4002 bytes/, assert_raises(BuildSupport::Error) { BuildSupport.read_release_notes(path) }.message)
    File.write(path, "\nПроверить оплату\n")
    assert_equal "Проверить оплату", BuildSupport.read_release_notes(path)
  end

  def test_release_notes_are_checked_after_pilot_cleanup
    path = File.join(@root, "notes.txt")
    ["<<<", "🚀", " < 🚀 \n"].each do |content|
      File.write(path, content)
      assert_match(/has no text/, assert_raises(BuildSupport::Error) { BuildSupport.read_release_notes(path) }.message)
    end
    File.write(path, "🚀 Проверить\r\n<оплату>\n")
    notes = BuildSupport.read_release_notes(path)
    assert_equal "Проверить\nоплату>", notes
    assert_equal notes, Pilot::BuildManager.sanitize_changelog(notes.dup)
  end

  def test_what_to_test_must_match_in_every_localization
    assert BuildSupport.what_to_test_updated?(["New\r\ntext\n", "New\ntext"], "New\ntext")
    [[], [nil], [""], ["Old"], ["New\ntext", "Old"]].each do |texts|
      refute BuildSupport.what_to_test_updated?(texts, "New\ntext")
    end
  end

  def test_group_must_be_of_the_expected_kind
    group = Struct.new(:name, :is_internal_group)
    groups = [group.new("QA", false), group.new("Team", true)]
    find = ->(name, internal) { BuildSupport.testflight_group!(groups, name, internal: internal).name }
    assert_equal "Team", find.call("Team", true)
    assert_equal "QA", find.call("QA", false)
    assert_match(/not internal/, assert_raises(BuildSupport::Error) { find.call("QA", true) }.message)
    assert_match(/not external/, assert_raises(BuildSupport::Error) { find.call("Team", false) }.message)
    assert_match(/not found/, assert_raises(BuildSupport::Error) { find.call("team", true) }.message)
  end

  def test_audience_separates_internal_builds
    build = BuildSupport::UploadedBuild.new("id", "1.2", "3")
    BuildSupport.validate_audience!(build, "INTERNAL_ONLY", internal_only: true)
    BuildSupport.validate_audience!(build, "APP_STORE_ELIGIBLE", internal_only: false)
    [["INTERNAL_ONLY", false], ["APP_STORE_ELIGIBLE", true], [nil, false], [nil, true]].each do |audience, internal_only|
      assert_raises(BuildSupport::Error) { BuildSupport.validate_audience!(build, audience, internal_only: internal_only) }
    end
  end

  def test_beta_review_is_requested_once
    build = BuildSupport::UploadedBuild.new("id", "1.2", "3")
    assert BuildSupport.needs_beta_review?(build, "READY_FOR_BETA_SUBMISSION")
    refute BuildSupport.needs_beta_review?(build, "WAITING_FOR_BETA_REVIEW")
    refute BuildSupport.needs_beta_review?(build, "IN_BETA_TESTING")
    ["BETA_REJECTED", "MISSING_EXPORT_COMPLIANCE", nil].each do |state|
      assert_raises(BuildSupport::Error) { BuildSupport.needs_beta_review?(build, state) }
    end
  end

  def test_testable_build_states
    build = BuildSupport::UploadedBuild.new("id", "1.2", "3")
    assert BuildSupport.testable_build?(build, "READY_FOR_BETA_TESTING")
    assert BuildSupport.testable_build?(build, "IN_BETA_TESTING")
    refute BuildSupport.testable_build?(build, "PROCESSING")
    refute BuildSupport.testable_build?(build, nil)
    error = assert_raises(BuildSupport::Error) { BuildSupport.testable_build?(build, "MISSING_EXPORT_COMPLIANCE") }
    assert_match(/1\.2 \(3\).*MISSING_EXPORT_COMPLIANCE/, error.message)
  end

  def test_attempted_step_is_remembered
    manifest = recorded_manifest
    refute manifest.attempted?("upload")
    assert_raises(RuntimeError) { manifest.step("upload") { raise "timeout" } }
    assert BuildSupport::Manifest.new(manifest.directory).attempted?("upload")
  end

  def test_uploaded_manifest_is_found_by_version_and_build
    write = lambda do |folder, build_number, status|
      directory = File.join(@root, "artifacts", folder, "1.2-#{build_number}")
      FileUtils.mkdir_p(directory)
      data = { "version" => "1.2", "build_number" => build_number, "commit" => folder, "steps" => { "app_store_binary" => { "status" => status } } }
      File.write(File.join(directory, "manifest.json"), JSON.generate(data))
      directory
    end
    damaged = write.call("a-app-store", "3", "done")
    File.write(File.join(damaged, "manifest.json"), "{")
    write.call("b-app-store", "3", "started")
    write.call("c-app-store", "3", "done")
    find = ->(number) { BuildSupport::Manifest.uploaded(File.join(@root, "artifacts"), BuildSupport::UploadedBuild.new("id", "1.2", number)) }

    assert_equal "c-app-store", find.call("3").data["commit"]
    assert_nil find.call("4")
  end

  def test_ipa_with_expected_contents_is_valid
    BuildSupport.validate_ipa!(ipa, plan)
  end

  def test_ipa_with_binary_info_plist_is_valid
    path = ipa
    directory = File.dirname(path)
    plist = CFPropertyList::List.new(file: File.join(directory, "Payload/Stepic.app/Info.plist"))
    plist.save(File.join(directory, "Payload/Stepic.app/Info.plist"), CFPropertyList::List::FORMAT_BINARY)
    assert_equal "bplist", File.binread(File.join(directory, "Payload/Stepic.app/Info.plist"), 6)
    Dir.chdir(directory) { system("zip", "-qr", "Stepic.ipa", "Payload") }

    BuildSupport.validate_ipa!(path, plan)
  end

  def test_ipa_requires_encryption_declaration
    [{ "ITSAppUsesNonExemptEncryption" => nil }, { "ITSAppUsesNonExemptEncryption" => true },
     { "ITSAppUsesNonExemptEncryption" => "false" }].each do |info|
      error = assert_raises(BuildSupport::Error) { BuildSupport.validate_ipa!(ipa(info), plan) }
      assert_match(/ITSAppUsesNonExemptEncryption/, error.message)
    end
  end

  def test_ipa_rejects_other_builds_and_flex
    error = assert_raises(BuildSupport::Error) { BuildSupport.validate_ipa!(ipa("CFBundleVersion" => "1"), plan) }
    assert_match(/CFBundleVersion/, error.message)
    error = assert_raises(BuildSupport::Error) { BuildSupport.validate_ipa!(ipa({}, "Frameworks/FLEX.framework/FLEX"), plan) }
    assert_match(/FLEX/, error.message)
    File.write(File.join(@root, "bad.ipa"), "data")
    assert_raises(BuildSupport::Error) { BuildSupport.validate_ipa!(File.join(@root, "bad.ipa"), plan) }
  end

  private

  # IPA with the app and an extension. A nil value removes the key.
  def ipa(info = {}, *files)
    directory = File.join(@root, "ipa")
    FileUtils.rm_rf(directory)
    app = File.join(directory, "Payload/Stepic.app")
    info = {
      "CFBundleIdentifier" => plan.app_bundle_id,
      "CFBundleShortVersionString" => plan.version,
      "CFBundleVersion" => plan.build_number,
      "ITSAppUsesNonExemptEncryption" => false,
    }.merge(info).compact
    { app => info, File.join(app, "PlugIns/1.appex") => { "CFBundleIdentifier" => "other" } }.each do |bundle, plist|
      FileUtils.mkdir_p(bundle)
      Xcodeproj::Plist.write_to_path(plist, File.join(bundle, "Info.plist"))
    end
    files.each do |file|
      FileUtils.mkdir_p(File.dirname(File.join(app, file)))
      File.write(File.join(app, file), "code")
    end
    Dir.chdir(directory) { system("zip", "-qr", "Stepic.ipa", "Payload") }
    File.join(directory, "Stepic.ipa")
  end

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
