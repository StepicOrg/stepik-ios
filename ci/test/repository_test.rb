require "minitest/autorun"
require "open3"
require "tmpdir"
require "yaml"
require_relative "../lint_changes"
require_relative "../preflight"

# Checks of commits, versions and changed files on temporary repositories.
class RepositoryTest < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)
  SCRIPT = File.join(ROOT, "ci/trusted_sha.sh")

  # Reports a violation for every line with "bad", with paths like the real SwiftLint.
  LINTER = <<~RUBY.freeze
    #!/usr/bin/env ruby
    require "json"
    items = Dir["**/*.swift"].flat_map do |path|
      File.readlines(path).each_with_index.select { |line, _| line.include?("bad") }.map do |_, index|
        { file: File.expand_path(path).delete_prefix("/private"), line: index + 1, rule_id: "rule", reason: "Bad" }
      end
    end
    puts JSON.generate(items)
  RUBY

  def setup
    @dir = File.realpath(Dir.mktmpdir)
    @origin = File.join(@dir, "origin")
    FileUtils.mkdir_p(File.join(@origin, "ci"))
    git(@origin, "init", "-q", "-b", "dev")
    FileUtils.cp(SCRIPT, File.join(@origin, "ci"))
    File.write(File.join(@origin, ".swiftlint.yml"), "")
  end

  def teardown
    FileUtils.rm_rf(@dir)
  end

  def test_only_released_commits_are_delivered
    released = commit("A.swift" => "a")
    git(@origin, "switch", "-qc", "feature")
    feature = commit("A.swift" => "b")
    git(@origin, "switch", "-q", "--detach")
    fork = commit("A.swift" => "c")
    git(@origin, "update-ref", "refs/pull/1/head", fork)
    git(@origin, "switch", "-q", "dev")
    git(@dir, "clone", "-q", @origin, "clone")
    git(clone, "fetch", "-q", "origin", "refs/pull/1/head")

    assert trusted(released, "released")
    assert_equal released, git(clone, "rev-parse", "HEAD").strip
    refute trusted(feature, "released")
    assert trusted(feature, "any")
    refute trusted(fork, "any")
    refute trusted(released[0, 10], "released")
    refute trusted("dev", "any")
    refute trusted("", "released")
  end

  def test_lint_reports_only_new_violations
    base = commit("Old.swift" => "bad\n", "Moved.swift" => "bad\nlong\nenough\ntext\n", "Locked.swift" => "x")
    git(@origin, "mv", "Moved.swift", "Renamed.swift")
    commit("Old.swift" => "ok\nbad\n", "New.swift" => "ok\nbad\n", "Locked.swift" => "\0GITCRYPT\0bad")
    linter = File.join(@dir, "swiftlint")
    File.write(linter, LINTER)
    File.chmod(0o755, linter)

    violations = LintChanges.new(linter, base, root: @origin).new_violations
    assert_equal ["New.swift"], violations.keys
    assert_equal 2, violations["New.swift"].first["line"]

    commit("Old.swift" => "bad\nbad\n")
    assert_equal %w[New.swift Old.swift], LintChanges.new(linter, base, root: @origin).new_violations.keys.sort
  end

  def test_preflight_compares_the_version_and_build
    plist = Xcodeproj::Plist.read_from_path(File.join(ROOT, "Stepic/Info-Release.plist"))
    version, build = plist.values_at("CFBundleShortVersionString", "CFBundleVersion")

    assert_equal build, Preflight.check!(ROOT, "Stepic Release", version, build).build_number
    assert_raises(BuildSupport::Error) { Preflight.check!(ROOT, "Stepic Release", version, "0") }
    assert_raises(BuildSupport::Error) { Preflight.check!(ROOT, "Stepic Develop", version, build) }
  end

  # Code of a pull request must not get secrets.
  def test_pull_requests_have_no_secrets
    Dir[File.join(ROOT, ".github/workflows/*.yml")].each do |path|
      text = File.read(path)
      # YAML reads the key "on" as true
      triggers = Array(YAML.safe_load(text)[true]).flatten.map(&:to_s)
      refute_includes triggers, "pull_request_target", path
      next unless triggers.include?("pull_request")

      assert_empty text.scan(/secrets\.(\w+)/).flatten.uniq - ["GITHUB_TOKEN"], path
      refute_match(/^\s+environment:/, text, path)
    end
  end

  private

  def clone
    File.join(@dir, "clone")
  end

  def trusted(sha, mode)
    _, status = Open3.capture2e("bash", SCRIPT, sha, mode, chdir: clone)
    status.success?
  end

  def commit(files)
    files.each { |path, text| File.binwrite(File.join(@origin, path), text) }
    git(@origin, "add", "-A")
    git(@origin, "commit", "-qm", "change")
    git(@origin, "rev-parse", "HEAD").strip
  end

  def git(directory, *arguments)
    output, status = Open3.capture2e("git", "-c", "user.name=Test", "-c", "user.email=test@example.com",
                                     "-c", "commit.gpgsign=false", "-C", directory, *arguments)
    assert status.success?, output
    output
  end
end
