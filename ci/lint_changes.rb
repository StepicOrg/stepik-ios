require "fileutils"
require "json"
require "open3"
require "tmpdir"

# Runs SwiftLint on the Swift files changed since a commit and stops on new
# violations. Old code has many, so a file may keep the ones it already had:
#   ruby ci/lint_changes.rb <swiftlint> <base>
class LintChanges
  ROOT = File.expand_path("..", __dir__)
  CONFIG = ".swiftlint.yml".freeze
  LOCKED = "\0GITCRYPT".b.freeze

  def initialize(swiftlint, base, root: ROOT)
    @swiftlint = File.expand_path(swiftlint)
    @base = base
    @root = root
  end

  # Returns { path => [violations of a rule that has more of them than before] }.
  def new_violations
    Dir.mktmpdir do |dir|
      pairs = changed_files.reject { |_, path| content("HEAD", path).start_with?(LOCKED) }
      before = lint(dir, "before", pairs.filter_map { |old, path| [path, content(merge_base, old)] if old })
      after = lint(dir, "after", pairs.map { |_, path| [path, content("HEAD", path)] })

      after.filter_map do |path, violations|
        old = (before[path] || []).group_by { |item| item["rule_id"] }.transform_values(&:size)
        added = violations.group_by { |item| item["rule_id"] }
                          .select { |rule, items| items.size > old.fetch(rule, 0) }.values.flatten
        [path, added] unless added.empty?
      end.to_h
    end
  end

  private

  def merge_base
    @merge_base ||= git("merge-base", @base, "HEAD").strip
  end

  # [old path or nil, new path]
  def changed_files
    fields = git("diff", "--name-status", "-z", "-M", "--diff-filter=AMR", merge_base, "HEAD").split("\0")
    files = []
    until fields.empty?
      status = fields.shift
      old = fields.shift
      new = status.start_with?("R") ? fields.shift : old
      files << [status == "A" ? nil : old, new] if new.end_with?(".swift")
    end
    files
  end

  # Both versions are linted at the same relative paths.
  def lint(dir, name, files)
    return {} if files.empty?

    directory = File.join(dir, name)
    files.each do |path, text|
      FileUtils.mkdir_p(File.dirname(File.join(directory, path)))
      File.binwrite(File.join(directory, path), text)
    end
    File.binwrite(File.join(directory, CONFIG), content("HEAD", CONFIG))
    output, = Open3.capture2(@swiftlint, "lint", "--quiet", "--reporter", "json", "--config", CONFIG, ".",
                             chdir: directory, err: File::NULL)
    # The threshold is about the number of violations and has no file. Paths may
    # start with /var or /private/var, so only the part after the directory is used.
    JSON.parse(output).select { |item| item["file"] }.group_by { |item| item["file"].split("/#{File.basename(dir)}/#{name}/", 2).last }
  rescue JSON::ParserError
    abort("::error::SwiftLint failed")
  end

  def content(commit, path)
    git("show", "#{commit}:#{path}")
  end

  def git(*arguments)
    output, status = Open3.capture2("git", "-C", @root, *arguments, binmode: true)
    abort("::error::git #{arguments.first} failed") unless status.success?

    output
  end
end

if $PROGRAM_NAME == __FILE__
  violations = LintChanges.new(*ARGV.values_at(0, 1)).new_violations
  violations.each do |path, items|
    items.each do |item|
      puts "::error file=#{path},line=#{item["line"] || 1}::#{item["reason"]} (#{item["rule_id"]})"
    end
  end
  abort("New SwiftLint violations in #{violations.size} files") unless violations.empty?
  puts "No new SwiftLint violations"
end
