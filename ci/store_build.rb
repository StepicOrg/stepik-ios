require "json"
require_relative "storage"

# Stores the dSYM of the delivered build and the full Xcode log. After a
# successful lane both are required. After a failed one it stores what exists.
#   ruby ci/store_build.rb <lane outcome> <scheme> <version> <build> <sha>
class StoreBuild
  def initialize(scheme, version, build, root: "artifacts", log: File.join(Dir.home, "Library/Logs/gym"))
    @expected = { "scheme" => scheme, "version" => version, "build_number" => build }
    @root = root
    @log_directory = log
  end

  def files
    [dsym, log].compact
  end

  def missing
    { "dSYM or its manifest" => dsym, "Xcode log" => log }.select { |_, path| path.nil? }.keys
  end

  # The directory with the logs, nil when it has no text.
  def log
    @log_directory if Dir[File.join(@log_directory, "**/*.log")].any? { |file| File.size?(file) }
  end

  # The dSYM named in the manifest of exactly this build, nil when it is missing.
  def dsym
    Dir[File.join(@root, "*/*/manifest.json")].sort.each do |path|
      data = JSON.parse(File.read(path))
      next unless data.slice(*@expected.keys) == @expected

      file = File.join(File.dirname(path), data.dig("files", "dsym").to_s)
      return file if File.file?(file) && !File.zero?(file)
    rescue JSON::ParserError
      next
    end
    nil
  end
end

if $PROGRAM_NAME == __FILE__
  require "tmpdir"

  outcome, scheme, version, build, sha = ARGV
  result = StoreBuild.new(scheme, version, build)
  begin
    unless result.files.empty?
      tag = ["build", scheme.downcase.tr(" ", "-"), version, build, *ENV.values_at("GITHUB_RUN_ID", "GITHUB_RUN_ATTEMPT")].join("-")
      names = Dir.mktmpdir do |directory|
        Storage.new.store(tag, "#{scheme} #{version} (#{build}) #{sha}", result.files, directory: directory)
      end
      puts "Stored in #{tag}: #{names.join(", ")}"
    end
  rescue Storage::Error => e
    abort("::error::#{e.message}")
  end
  # After storing, so that the existing files are kept in any case
  if outcome == "success" && result.missing.any?
    abort("::error::The build was delivered, but these files are missing: #{result.missing.join(", ")}")
  end
end
