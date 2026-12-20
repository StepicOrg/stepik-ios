require "minitest/autorun"
require "tmpdir"
require_relative "../storage"

class StorageTest < Minitest::Test
  ENVIRONMENT = { "BUILD_STORAGE_REPOSITORY" => "owner/builds", "BUILD_STORAGE_TOKEN" => "token" }.freeze

  def setup
    @commands = []
    @private = "true"
    @releases = ""
    @runner = lambda do |env, *command|
      assert_equal "token", env["GH_TOKEN"]
      @commands << command
      output = command.include?(".private") ? @private : @releases
      [output, true]
    end
  end

  def test_directories_are_packed_and_uploaded
    Dir.mktmpdir do |dir|
      build = File.join(dir, "1.221-450")
      FileUtils.mkdir_p(File.join(build, "App.xcarchive"))
      File.write(File.join(build, "manifest.json"), "{}")

      names = storage.store("build-1", "Title", [build, File.join(dir, "missing")], directory: dir)

      assert_equal ["1.221-450"], names
      create = @commands.last
      assert_equal %w[gh release create build-1 --repo owner/builds --prerelease], create.first(7)
      listing, = Open3.capture2("tar", "-tzf", create.last)
      assert_includes listing, "1.221-450/manifest.json"
    end
  end

  def test_public_storage_is_refused
    @private = "false"
    Dir.mktmpdir do |dir|
      error = assert_raises(Storage::Error) { storage.store("build-1", "Title", [dir], directory: dir) }
      assert_match(/not a private/, error.message)
    end
    assert_raises(Storage::Error) { storage.prune }
    refute(@commands.any? { |command| command.include?("release") })
  end

  def test_missing_settings_and_files_are_reported
    assert_raises(Storage::Error) { Storage.new(env: {}) }
    assert_raises(Storage::Error) { Storage.new(env: ENVIRONMENT.merge("BUILD_STORAGE_TOKEN" => "")) }
    assert_raises(Storage::Error) { storage.store("build-1", "Title", ["/missing"], directory: "/tmp") }
    assert_raises(Storage::Error) { storage.store("other-1", "Title", [__FILE__], directory: "/tmp") }
  end

  def test_only_expired_prereleases_are_deleted
    @releases = [
      ["build-old", true, "2026-01-01T00:00:00Z"],
      ["build-released", false, "2026-01-01T00:00:00Z"],
      ["build-new", true, "2026-11-01T00:00:00Z"],
      ["tests-old", true, "2026-11-01T00:00:00Z"],
      ["manual", true, "2020-01-01T00:00:00Z"],
    ].map { |tag, prerelease, date| JSON.generate(tag_name: tag, prerelease: prerelease, created_at: date) }.join("\n")

    assert_equal 2, storage.prune(now: Time.utc(2026, 12, 20))
    assert_equal %w[build-old tests-old], @commands.select { |command| command.include?("delete") }.map { |command| command[3] }
  end

  def test_errors_have_no_repository_name
    @runner = ->(*) { ["", false] }
    error = assert_raises(Storage::Error) { storage.prune }
    refute_includes error.message, "owner"
  end

  private

  def storage
    Storage.new(env: ENVIRONMENT, runner: @runner)
  end
end
