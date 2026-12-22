require "cfpropertylist"
require "digest"
require "fileutils"
require "json"
require "open3"
require "time"
require "tmpdir"
require "xcodeproj"

# Project inspection, temporary build settings and the build manifest used by
# the Fastfile. Kept free of fastlane actions so it can be tested on its own:
# bundle exec ruby fastlane/test/build_support_test.rb
module BuildSupport
  class Error < StandardError; end

  # A build in App Store Connect. Has the same readers as Plan.
  UploadedBuild = Struct.new(:app_bundle_id, :version, :build_number)

  # Targets, bundle identifiers and versions for one scheme.
  class Plan
    APP_STORE_VERSION = /\A\d+(\.\d+){0,2}\z/
    BUILD_NUMBER = /\A\d+(\.\d+){0,2}\z/

    attr_reader :scheme, :configuration, :targets, :bundle_ids, :version, :build_number

    def initialize(project_path:, scheme:, schemes:, configurations:)
      raise Error, "Missing scheme parameter. Known schemes: #{schemes.keys.join(", ")}" if scheme.to_s.empty?

      @scheme = scheme
      @targets = schemes[scheme]
      raise Error, "Unknown scheme '#{scheme}'. Known schemes: #{schemes.keys.join(", ")}" if @targets.nil?

      @configuration = configurations[scheme]
      raise Error, "No build configuration for scheme '#{scheme}'" if @configuration.nil?

      @root = File.dirname(File.expand_path(project_path))
      project = Xcodeproj::Project.open(project_path)
      settings = @targets.to_h { |name| [name, BuildSupport.build_configuration(project, name, @configuration)] }

      @bundle_ids = settings.to_h { |name, config| [name, bundle_id(name, config)] }
      @version = common_value(settings, "CFBundleShortVersionString")
      @build_number = common_value(settings, "CFBundleVersion")
      validate_bundle_ids
      raise Error, "Build number must contain only integers, got '#{@build_number}'" unless @build_number.match?(BUILD_NUMBER)
    end

    def app_bundle_id
      bundle_ids[targets.first]
    end

    def validate_app_store_version!
      return if version.match?(APP_STORE_VERSION)

      raise Error, "App Store version must be one to three integers, got '#{version}' for scheme '#{scheme}'"
    end

    # { target => profile name } from match's { bundle id => profile name }.
    def profiles_by_target(profile_mapping)
      bundle_ids.to_h do |target, identifier|
        profile = (profile_mapping || {})[identifier]
        raise Error, "match returned no provisioning profile for #{identifier} (#{target})" if profile.to_s.empty?

        [target, profile]
      end
    end

    private

    def bundle_id(target, config)
      value = config.build_settings["PRODUCT_BUNDLE_IDENTIFIER"].to_s
      return value if value.match?(/\A[A-Za-z0-9.-]+\z/)

      raise Error, "Invalid bundle identifier '#{value}' for #{target} (#{configuration})"
    end

    def validate_bundle_ids
      targets.drop(1).each do |target|
        next if bundle_ids[target].start_with?("#{app_bundle_id}.")

        raise Error, "Identifier #{bundle_ids[target]} of #{target} must start with '#{app_bundle_id}.'"
      end
      return if bundle_ids.values.map(&:downcase).uniq.size == bundle_ids.size

      raise Error, "Targets share a bundle identifier: #{bundle_ids.map { |name, id| "#{name}=#{id}" }.join(", ")}"
    end

    def common_value(settings, key)
      values = settings.to_h { |name, config| [name, plist_value(name, config, key)] }
      return values.values.first if values.values.uniq.one?

      raise Error, "#{key} differs between targets: #{values.map { |name, value| "#{name}=#{value}" }.join(", ")}"
    end

    def plist_value(target, config, key)
      plist = config.build_settings["INFOPLIST_FILE"].to_s.sub(%r{\A\$[({]SRCROOT[)}]/}, "")
      path = File.join(@root, plist)
      raise Error, "Info.plist of #{target} (#{configuration}) not found: #{plist}" unless File.file?(path)

      value = Xcodeproj::Plist.read_from_path(path)[key].to_s
      value = value.gsub(/\$[({](\w+)[)}]/) { config.build_settings[Regexp.last_match(1)].to_s }
      raise Error, "#{key} is empty in #{plist}" if value.empty?

      value
    end
  end

  # Applies build settings to project.pbxproj for the duration of a block and
  # restores the original bytes afterwards.
  #
  # The edit is prepared on a copy, journaled and only then moved into place.
  # If the process is killed, `recover` puts the original back on the next run.
  class ProjectPatch
    def initialize(project_path)
      @project_path = File.expand_path(project_path)
      @pbxproj = File.join(@project_path, "project.pbxproj")
      @backup = "#{@pbxproj}.fastlane-backup"
      @journal = "#{@pbxproj}.fastlane-journal"
    end

    # Returns true when an interrupted run was rolled back.
    def recover
      unless File.exist?(@journal)
        # Killed before the project was touched: the backup is not needed.
        FileUtils.rm_f(@backup)
        return false
      end

      state = JSON.parse(File.read(@journal))
      current = digest(@pbxproj)
      if current == state["patched"]
        raise Error, "Backup #{@backup} is missing or damaged" unless File.exist?(@backup) && digest(@backup) == state["original"]

        replace(File.binread(@backup))
      elsif current != state["original"]
        raise Error, "#{@pbxproj} was edited after an interrupted build. Review it against #{@backup}, " \
                     "then delete #{@journal}"
      end
      clean_up
      current == state["patched"]
    end

    def apply(configuration:, profiles:, team_id:)
      recover
      original = File.binread(@pbxproj)
      patched = patched_content(configuration, profiles, team_id)

      File.binwrite(@backup, original)
      write_atomically(@journal, JSON.generate("original" => Digest::SHA256.hexdigest(original),
                                               "patched" => Digest::SHA256.hexdigest(patched)))
      begin
        replace(patched)
        yield
      ensure
        replace(original)
        clean_up
      end
    end

    private

    def patched_content(configuration, profiles, team_id)
      Dir.mktmpdir do |dir|
        copy = File.join(dir, File.basename(@project_path))
        FileUtils.mkdir_p(copy)
        FileUtils.cp(@pbxproj, copy)
        project = Xcodeproj::Project.open(copy)

        profiles.each do |target, profile|
          settings = BuildSupport.build_configuration(project, target, configuration).build_settings
          # SDK-specific values would win over the generic ones set below.
          settings.delete_if { |key, _| key.match?(/\A(CODE_SIGN_IDENTITY|DEVELOPMENT_TEAM|PROVISIONING_PROFILE_SPECIFIER|PROVISIONING_PROFILE)\[/) }
          settings["CODE_SIGN_STYLE"] = "Manual"
          settings["CODE_SIGN_IDENTITY"] = "iPhone Distribution"
          settings["DEVELOPMENT_TEAM"] = team_id
          settings["PROVISIONING_PROFILE_SPECIFIER"] = profile
        end

        project.save
        File.binread(File.join(copy, "project.pbxproj"))
      end
    end

    def replace(content)
      write_atomically(@pbxproj, content)
    end

    def write_atomically(path, content)
      temporary = "#{path}.fastlane-tmp"
      File.binwrite(temporary, content)
      File.rename(temporary, path)
    end

    def clean_up
      # Journal first: a backup without a journal is harmless.
      FileUtils.rm_f(@journal)
      FileUtils.rm_f(@backup)
    end

    def digest(path)
      Digest::SHA256.file(path).hexdigest
    end
  end

  # manifest.json next to the IPA. Describes the build and records finished
  # external operations, so that a repeated run continues instead of redoing.
  class Manifest
    FILE_NAME = "manifest.json".freeze
    FILES = %w[ipa dsym archive].freeze

    attr_reader :directory, :data

    def self.directory(root, plan, export_method)
      slug = [plan.scheme.downcase.gsub(/[^a-z0-9]+/, "-"), export_method].join("-")
      File.join(root, slug, "#{plan.version}-#{plan.build_number}")
    end

    # The manifest of a build that was uploaded from this Mac, nil for other builds.
    def self.uploaded(root, build)
      Dir[File.join(root, "*-app-store", "*", FILE_NAME)].sort.each do |path|
        manifest = new(File.dirname(path))
        data = manifest.data
        next unless data.values_at("version", "build_number") == [build.version, build.build_number]
        return manifest if data.dig("steps", "app_store_binary", "status") == "done"
      rescue Error
        # A damaged manifest of some build must not stop the others
        next
      end
      nil
    end

    def initialize(directory)
      @directory = directory
      path = File.join(directory, FILE_NAME)
      @data = File.exist?(path) ? JSON.parse(File.read(path)) : {}
    rescue JSON::ParserError
      raise Error, "#{path} is damaged. Check what was already uploaded, then remove #{directory}"
    end

    # True when the stored build was made from the same sources and settings and is intact.
    def reusable?(source)
      return false unless data["source_digest"] == source

      FILES.all? do |name|
        data.dig("files", name) && File.exist?(file(name)) &&
          data.dig("sha256", name) == BuildSupport.content_digest(file(name))
      end
    end

    # True when the step was started, with any result.
    def attempted?(name)
      steps.key?(name)
    end

    # A build number that has left this machine must not get another binary.
    def ensure_replaceable!
      used = steps.keys
      return if used.empty?

      raise Error, "Build #{data["version"]} (#{data["build_number"]}) was already sent (#{used.join(", ")}) " \
                   "from different sources or build settings, or its files are damaged. Increment the build number"
    end

    def record_build(plan:, export_method:, source:, commit:, files:, toolchain:)
      missing = files.select { |_, path| path.to_s.empty? || !File.exist?(path) }.keys
      raise Error, "The build did not produce: #{missing.join(", ")}" unless missing.empty?

      BuildSupport.validate_symbols!(files.fetch("dsym"))
      BuildSupport.validate_archive!(files.fetch("archive"), plan.bundle_ids.values)

      @data = {
        "scheme" => plan.scheme,
        "configuration" => plan.configuration,
        "export_method" => export_method,
        "version" => plan.version,
        "build_number" => plan.build_number,
        "bundle_ids" => plan.bundle_ids,
        "commit" => commit,
        "source_digest" => source,
        "toolchain" => toolchain,
        "created_at" => Time.now.utc.iso8601,
        "files" => files.transform_values { |path| File.basename(path) },
        "sha256" => files.transform_values { |path| BuildSupport.content_digest(path) },
        "steps" => {},
      }
      save
    end

    def file(name)
      File.join(directory, data.fetch("files").fetch(name))
    end

    # Runs the block unless the step is finished.
    #
    # A step left in "started" may have reached the service. It is repeated
    # only when `unfinished` is "retry", and skipped when `unfinished` is
    # "done" or `confirm` finds the result. Otherwise the run stops.
    def step(name, unfinished: nil, confirm: nil)
      unless [nil, "retry", "done"].include?(unfinished)
        raise Error, "Wrong unfinished parameter '#{unfinished}', expected retry or done"
      end
      return false if steps.dig(name, "status") == "done"

      if steps.dig(name, "status") == "started" && unfinished != "retry"
        unless unfinished == "done" || confirm&.call
          raise Error, "The result of step '#{name}' for build #{data["version"]} (#{data["build_number"]}) is unknown. " \
                       "Check the service, then run the lane again with unfinished:done if it went through " \
                       "or unfinished:retry if it did not"
        end
        mark(name, "done")
        return false
      end

      mark(name, "started")
      yield
      mark(name, "done")
      true
    end

    private

    def steps
      data["steps"] ||= {}
    end

    def mark(name, status)
      steps[name] = { "status" => status, "at" => Time.now.utc.iso8601 }
      save
    end

    def save
      FileUtils.mkdir_p(directory)
      path = File.join(directory, FILE_NAME)
      File.write("#{path}.tmp", JSON.pretty_generate(data) + "\n")
      File.rename("#{path}.tmp", path)
    end
  end

  module_function

  def build_configuration(project, target_name, configuration)
    target = project.native_targets.find { |item| item.name == target_name }
    raise Error, "Target '#{target_name}' not found in the project" if target.nil?

    target.build_configurations.find { |item| item.name == configuration } ||
      raise(Error, "Configuration '#{configuration}' not found for target '#{target_name}'")
  end

  def require_env!(names, env = ENV)
    missing = names.select { |name| env[name].to_s.strip.empty? }
    return if missing.empty?

    raise Error, "Missing environment variables: #{missing.join(", ")}. Set them in fastlane/.env or in the CI secrets"
  end

  # Interprets App Store Connect processing states of one version and build.
  # A build that failed processing is unusable and keeps its number occupied.
  def accepted_build?(plan, states)
    return true if states.any? { |state| %w[VALID PROCESSING].include?(state) }

    failed = states & %w[FAILED INVALID]
    return false if failed.empty?

    raise Error, "App Store Connect could not process build #{plan.version} (#{plan.build_number}): #{failed.join(", ")}. " \
                 "Check the email from Apple, fix the cause, increment the build number and run the lane again"
  end

  # Apple limits What to Test to 4000 characters, but pilot cuts it at 4000 bytes.
  MAX_RELEASE_NOTES_BYTES = 4000

  # What to Test for TestFlight, without the characters that pilot removes.
  def read_release_notes(path)
    require "pilot"
    raise Error, "Release notes not found: #{path}" unless File.file?(path)

    notes = File.read(path, encoding: "UTF-8").delete_prefix("\uFEFF").strip
    raise Error, "#{path} is not valid UTF-8" unless notes.valid_encoding?

    notes = Pilot::BuildManager.strip_less_than_sign(Pilot::BuildManager.strip_emoji(notes.gsub("\r\n", "\n"))).strip
    raise Error, "#{path} has no text. Emoji and < do not count. Describe what to test" if notes.empty?
    return notes if notes.bytesize <= MAX_RELEASE_NOTES_BYTES

    raise Error, "#{path} has #{notes.bytesize} bytes, the limit is #{MAX_RELEASE_NOTES_BYTES}"
  end

  # True when every localization has the notes. pilot updates all of them.
  def what_to_test_updated?(texts, notes)
    texts.any? && texts.all? { |text| text.to_s.gsub("\r\n", "\n").strip == notes }
  end

  # Finds the group by its exact name and rejects groups of the other kind.
  def testflight_group!(groups, name, internal:)
    matches = groups.select { |group| group.name == name }
    raise Error, "TestFlight group '#{name}' not found" if matches.empty?

    matches.find { |group| !!group.is_internal_group == internal } ||
      raise(Error, "TestFlight group '#{name}' is not #{internal ? "internal" : "external"}")
  end

  # Builds exported with testFlightInternalTestingOnly are INTERNAL_ONLY.
  def validate_audience!(build, audience, internal_only:)
    expected = internal_only ? "INTERNAL_ONLY" : "APP_STORE_ELIGIBLE"
    return if audience == expected

    raise Error, "Build #{build.version} (#{build.build_number}) has audience #{audience.inspect}, expected #{expected}"
  end

  # True before Beta App Review, false when the build is in review or past it.
  def needs_beta_review?(build, state)
    return true if state == "READY_FOR_BETA_SUBMISSION"
    return false if %w[WAITING_FOR_BETA_REVIEW IN_BETA_REVIEW BETA_APPROVED READY_FOR_BETA_TESTING IN_BETA_TESTING].include?(state)

    raise Error, "Build #{build.version} (#{build.build_number}) can not be given to external testers, " \
                 "TestFlight state: #{state.inspect}"
  end

  # Interprets the internal TestFlight state. False while it may still change.
  def testable_build?(build, state)
    return true if %w[READY_FOR_BETA_TESTING IN_BETA_TESTING].include?(state)
    return false if [nil, "PROCESSING"].include?(state)

    raise Error, "Build #{build.version} (#{build.build_number}) can not be tested, TestFlight state: #{state}"
  end

  # Requires the planned app and version, the encryption declaration and no FLEX.
  def validate_ipa!(path, plan)
    name = File.basename(path)
    listing, status = Open3.capture2("unzip", "-Z1", path, err: File::NULL)
    entries = listing.lines.map(&:chomp)
    info = entries.grep(%r{\APayload/[^/]+\.app/Info\.plist\z})
    raise Error, "#{name} is damaged or has no app" unless status.success? && info.one?
    raise Error, "#{name} contains FLEX" if entries.any? { |entry| entry.match?(%r{/FLEX\.(framework|bundle)/}i) }

    Dir.mktmpdir do |dir|
      content, status = Open3.capture2("unzip", "-p", path, info.first, binmode: true)
      raise Error, "Info.plist of #{name} can not be read" unless status.success?

      File.binwrite(File.join(dir, "Info.plist"), content)
      expected = {
        "CFBundleIdentifier" => plan.app_bundle_id,
        "CFBundleShortVersionString" => plan.version,
        "CFBundleVersion" => plan.build_number,
      }
      expected.each do |key, value|
        actual = plist_string(dir, key)
        raise Error, "#{key} in #{name} is '#{actual}', expected '#{value}'" if actual != value
      end
      next if plist_string(dir, "ITSAppUsesNonExemptEncryption", type: "bool") == "false"

      raise Error, "ITSAppUsesNonExemptEncryption in #{name} must be the boolean false"
    end
  end

  # Requires an intact ZIP with at least one non-empty DWARF file.
  def validate_symbols!(path)
    listing, status = Open3.capture2e("unzip", "-l", path)
    _, integrity = Open3.capture2e("unzip", "-tqq", path) if status.success?
    symbols = listing.lines.any? { |line| line.match?(%r{\A\s*[1-9]\d*\s.*\.dSYM/Contents/Resources/DWARF/[^/]+\s*\z}) }
    raise Error, "#{File.basename(path)} is damaged or has no symbols" unless status.success? && integrity.success? && symbols
  end

  # Requires the app and all extensions, each with its executable, and dSYMs.
  def validate_archive!(path, bundle_ids)
    bundles = Dir[File.join(path, "Products/Applications/*.app"), File.join(path, "Products/Applications/*.app/PlugIns/*.appex")]
    found = bundles.filter_map do |bundle|
      executable = plist_string(bundle, "CFBundleExecutable")
      next if executable.empty? || !File.size?(File.join(bundle, executable))

      plist_string(bundle, "CFBundleIdentifier")
    end
    missing = bundle_ids - found
    raise Error, "#{File.basename(path)} is incomplete, missing: #{missing.join(", ")}" unless missing.empty?
    return if Dir[File.join(path, "dSYMs/*.dSYM/Contents/Resources/DWARF/*")].any? { |file| File.size?(file) }

    raise Error, "#{File.basename(path)} has no symbols"
  end

  # Empty for a missing key, a value of another type or an unreadable file.
  def plist_string(bundle, key, type: nil)
    # Built apps have binary property lists, Xcodeproj::Plist does not read them.
    plist = CFPropertyList::List.new(file: File.join(bundle, "Info.plist"))
    value = CFPropertyList.native_types(plist.value)[key]
    return "" if type == "bool" && ![true, false].include?(value)

    value.to_s.strip
  rescue StandardError
    ""
  end

  # Digest of a file, or of all names and contents in a directory.
  def content_digest(path)
    return Digest::SHA256.file(path).hexdigest unless File.directory?(path)

    digest = Digest::SHA256.new
    Dir.glob("**/*", File::FNM_DOTMATCH, base: path).sort.each do |name|
      full_path = File.join(path, name)
      content = if File.symlink?(full_path)
                  File.readlink(full_path)
                elsif File.file?(full_path)
                  Digest::SHA256.file(full_path).hexdigest
                end
      digest << "#{name}\0#{content}\0" if content
    end
    digest.hexdigest
  end

  # Store texts can change after the binary is uploaded without a new build.
  NON_BUILD_PATHS = [":(exclude)fastlane/metadata", ":(exclude)fastlane/release-notes.txt"].freeze

  # Environment variables that change build settings without touching the sources.
  BUILD_OVERRIDES = /\A(GYM_\w+|XCODE_XCCONFIG_FILE)\z/

  # Digest of everything that can affect the binary, including local changes
  # and build settings passed through the environment.
  def source_digest(root, env = ENV)
    digest = Digest::SHA256.new
    env.to_h.select { |name, value| name.match?(BUILD_OVERRIDES) && !value.to_s.empty? }.sort.each do |name, value|
      path = File.expand_path(value, root)
      digest << "#{name}\0#{value}\0" << (File.file?(path) ? Digest::SHA256.file(path).hexdigest : "")
    end
    digest << git(root, "ls-tree", "-r", "--full-tree", "HEAD").lines.reject { |line| non_build_path?(line) }.join
    digest << git(root, "diff", "HEAD", "--binary", "--", ".", *NON_BUILD_PATHS)
    git(root, "ls-files", "--others", "--exclude-standard", "-z", "--", ".", *NON_BUILD_PATHS).split("\0").sort.each do |path|
      full_path = File.join(root, path)
      digest << path << (File.file?(full_path) ? Digest::SHA256.file(full_path).hexdigest : "")
    end
    digest.hexdigest
  end

  def commit(root)
    git(root, "rev-parse", "HEAD").strip
  end

  def git(root, *arguments)
    output, status = Open3.capture2("git", "-C", root, *arguments, binmode: true)
    raise Error, "git #{arguments.first} failed" unless status.success?

    output
  end

  def non_build_path?(tree_line)
    tree_line.split("\t", 2).last.to_s.start_with?("fastlane/metadata/", "fastlane/release-notes.txt")
  end
end
