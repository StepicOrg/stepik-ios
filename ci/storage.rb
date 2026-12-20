require "json"
require "open3"
require "time"

# Keeps build results as releases of a private repository. Artifacts of this
# repository are public, so builds, symbols and raw logs must not get there.
#
#   ruby ci/storage.rb store <tag> <title> <path>...
#   ruby ci/storage.rb prune
#
# Needs BUILD_STORAGE_REPOSITORY (owner/name) and BUILD_STORAGE_TOKEN.
class Storage
  class Error < StandardError; end

  # Days. A release without the pre-release mark is never deleted.
  RETENTION = { "build-" => 180, "tests-" => 30 }.freeze
  # GitHub accepts release files under 2 GiB.
  MAX_SIZE = (2 * 1024**3) - 1

  def initialize(env: ENV, runner: nil)
    @repository = env["BUILD_STORAGE_REPOSITORY"].to_s
    @token = env["BUILD_STORAGE_TOKEN"].to_s
    raise Error, "BUILD_STORAGE_REPOSITORY must be owner/name, see docs/ci.md" unless @repository.match?(%r{\A[\w.-]+/[\w.-]+\z})
    raise Error, "BUILD_STORAGE_TOKEN is not set, see docs/ci.md" if @token.empty?

    @runner = runner || method(:run)
  end

  # Uploads every existing path as <name>.tar.gz.
  def store(tag, title, paths, directory:)
    raise Error, "Wrong tag '#{tag}'" unless RETENTION.keys.any? { |prefix| tag.start_with?(prefix) } && tag.match?(/\A[\w.-]+\z/)

    existing = paths.select { |path| File.exist?(path) }
    raise Error, "Nothing to store: #{paths.map { |path| File.basename(path) }.join(", ")}" if existing.empty?

    ensure_private!
    archives = existing.map { |path| pack(path, directory) }
    gh("release", "create", tag, "--repo", @repository, "--prerelease", "--title", title, "--notes", "", *archives)
    existing.map { |path| File.basename(path) }
  end

  def prune(now: Time.now)
    ensure_private!
    expired(releases, now).each do |release|
      gh("release", "delete", release["tag_name"], "--repo", @repository, "--yes", "--cleanup-tag")
    end.size
  end

  def expired(releases, now)
    releases.select do |release|
      days = RETENTION.find { |prefix, _| release["tag_name"].start_with?(prefix) }&.last
      days && release["prerelease"] && Time.parse(release["created_at"]) < now - (days * 24 * 60 * 60)
    end
  end

  private

  # A wrong repository name or changed settings must not publish the builds.
  def ensure_private!
    visibility = gh("api", "repos/#{@repository}", "--jq", ".private").strip
    raise Error, "The build storage is not a private repository" unless visibility == "true"
  end

  def releases
    gh("api", "repos/#{@repository}/releases", "--paginate", "--jq", ".[] | {tag_name, prerelease, created_at: (.published_at // .created_at)}")
      .lines.map { |line| JSON.parse(line) }
  end

  def pack(path, directory)
    archive = File.join(directory, "#{File.basename(path)}.tar.gz")
    _, status = Open3.capture2e("tar", "-czf", archive, "-C", File.dirname(path), File.basename(path))
    raise Error, "#{File.basename(path)} was not packed" unless status.success?
    raise Error, "#{File.basename(archive)} is larger than 2 GiB" if File.size(archive) > MAX_SIZE

    archive
  end

  def gh(*arguments)
    output, success = @runner.call({ "GH_TOKEN" => @token }, "gh", *arguments)
    return output if success

    raise Error, "gh #{arguments.first} failed, check the token and the storage repository"
  end

  # Errors of gh may contain the name of the private repository, so they are dropped.
  def run(env, *command)
    output, status = Open3.capture2(env, *command, err: File::NULL)
    [output, status.success?]
  end
end

if $PROGRAM_NAME == __FILE__
  require "tmpdir"

  begin
    case ARGV.shift
    when "store"
      tag, title, *paths = ARGV
      names = Dir.mktmpdir { |directory| Storage.new.store(tag.to_s, title.to_s, paths, directory: directory) }
      puts "Stored in #{tag}: #{names.join(", ")}"
    when "prune"
      puts "Deleted expired releases: #{Storage.new.prune}"
    else
      raise Storage::Error, "Expected store or prune"
    end
  rescue Storage::Error => e
    abort("::error::#{e.message}")
  end
end
