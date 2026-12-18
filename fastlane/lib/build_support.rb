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
      validate_extensions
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

    def validate_extensions
      bundle_ids.each_value do |identifier|
        next if identifier == app_bundle_id || identifier.start_with?("#{app_bundle_id}.")

        raise Error, "Extension identifier #{identifier} must start with #{app_bundle_id}."
      end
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

    def apply(configuration:, profiles:, team_id:, beta_target: nil)
      recover
      original = File.binread(@pbxproj)
      patched = patched_content(configuration, profiles, team_id, beta_target)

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

    def patched_content(configuration, profiles, team_id, beta_target)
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
        add_beta_flag(project, beta_target, configuration) if beta_target

        project.save
        File.binread(File.join(copy, "project.pbxproj"))
      end
    end

    def add_beta_flag(project, target, configuration)
      settings = BuildSupport.build_configuration(project, target, configuration).build_settings
      conditions = Array(settings["SWIFT_ACTIVE_COMPILATION_CONDITIONS"] || "$(inherited)").join(" ").split
      settings["SWIFT_ACTIVE_COMPILATION_CONDITIONS"] = (conditions | ["BETA_PROFILE"]).join(" ")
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

    def initialize(directory)
      @directory = directory
      path = File.join(directory, FILE_NAME)
      @data = File.exist?(path) ? JSON.parse(File.read(path)) : {}
    rescue JSON::ParserError
      raise Error, "#{path} is damaged. Check what was already uploaded, then remove #{directory}"
    end

    # True when the stored build was made from the same source and is intact.
    def reusable?(source)
      return false unless data["source_digest"] == source

      FILES.all? { |name| data.dig("files", name) && File.exist?(file(name)) } &&
        data["ipa_sha256"] == Digest::SHA256.file(file("ipa")).hexdigest
    end

    # A build number that has left this machine must not get another binary.
    def ensure_replaceable!
      used = steps.keys
      return if used.empty?

      raise Error, "Build #{data["version"]} (#{data["build_number"]}) was already sent (#{used.join(", ")}) " \
                   "from different sources or its files are damaged. Increment the build number"
    end

    def record_build(plan:, export_method:, source:, commit:, files:, toolchain:)
      missing = files.select { |_, path| path.to_s.empty? || !File.exist?(path) }.keys
      raise Error, "The build did not produce: #{missing.join(", ")}" unless missing.empty?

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
        "ipa_sha256" => Digest::SHA256.file(files.fetch("ipa")).hexdigest,
        "steps" => {},
      }
      save
    end

    def file(name)
      File.join(directory, data.fetch("files").fetch(name))
    end

    # Runs the block unless the step is finished. The block receives true when
    # an earlier attempt started the step and its outcome is unknown.
    def step(name)
      return false if steps.dig(name, "status") == "done"

      interrupted = steps.dig(name, "status") == "started"
      mark(name, "started")
      yield interrupted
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

  # Store texts can change after the binary is uploaded without a new build.
  NON_BUILD_PATHS = [":(exclude)fastlane/metadata", ":(exclude)fastlane/release-notes.txt"].freeze

  # Digest of everything that can affect the binary, including local changes.
  def source_digest(root)
    digest = Digest::SHA256.new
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
