require "minitest/autorun"
require "open3"
require "tmpdir"
require "yaml"
require_relative "../store_build"

class StoreBuildTest < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)
  BUILD = ["Stepic Release", "1.2", "3"].freeze

  def setup
    @dir = Dir.mktmpdir
    FileUtils.mkdir_p(File.join(@dir, "bin"))
    # Answers the privacy check and records the uploaded files
    gh = File.join(@dir, "bin/gh")
    File.write(gh, <<~SH)
      #!/bin/bash
      if [[ $1 == api ]]; then echo true; exit; fi
      for file in "$@"; do [[ $file == *.tar.gz ]] && basename "$file" >> "#{@dir}/uploaded"; done
      exit 0
    SH
    File.chmod(0o755, gh)
  end

  def teardown
    FileUtils.rm_rf(@dir)
  end

  def test_dsym_and_log_are_stored
    add_log
    add_build
    assert store("success")
    assert_equal %w[App.app.dSYM.zip.tar.gz gym.tar.gz], uploaded
  end

  def test_delivered_build_needs_its_manifest
    add_log
    refute store("success")
    assert_equal %w[gym.tar.gz], uploaded
  end

  def test_delivered_build_needs_its_manifest_without_log
    refute store("success")
    assert_empty uploaded
  end

  def test_delivered_build_needs_its_dsym
    add_log
    File.delete(add_build)
    refute store("success")

    File.write(add_build, "")
    refute store("success")
    assert_equal %w[gym.tar.gz gym.tar.gz], uploaded
  end

  def test_delivered_build_needs_its_log
    add_build
    refute store("success")

    add_log(nil)
    refute store("success")

    add_log("")
    refute store("success")
    assert_equal ["App.app.dSYM.zip.tar.gz"] * 3, uploaded
  end

  def test_other_and_damaged_manifests_are_not_accepted
    add_log
    add_build(directory: "other", build: "2")
    File.write(File.join(File.dirname(add_build(directory: "damaged")), "manifest.json"), "{")
    refute store("success")
    assert_equal %w[gym.tar.gz], uploaded
  end

  def test_failed_lane_stores_what_exists
    assert store("failure")
    assert store("skipped")
    assert_empty uploaded

    add_log
    assert store("failure")
    assert_equal %w[gym.tar.gz], uploaded
  end

  # Without the webhook the result of the delivery would not reach Slack.
  def test_delivery_requires_the_slack_webhook
    steps = YAML.safe_load(File.read(File.join(ROOT, ".github/workflows/testflight.yml"))).dig("jobs", "deliver", "steps")
    index = steps.index { |step| step["name"] == "Check the Slack webhook" }
    assert_operator index, :<, steps.index { |step| step["name"] == "Unlock encrypted files" }
    assert_equal "${{ secrets.SLACK_URL }}", steps[index].dig("env", "SLACK_URL")

    results = ["", " ", "https://example.com"].map do |url|
      Open3.capture2e({ "SLACK_URL" => url }, "bash", "-eo", "pipefail", "-c", steps[index]["run"]).last.success?
    end
    assert_equal [false, false, true], results
  end

  private

  # Without a text creates only the directory.
  def add_log(text = "log")
    directory = File.join(@dir, "Library/Logs/gym")
    FileUtils.mkdir_p(directory)
    File.write(File.join(directory, "Stepic.log"), text) if text
  end

  def add_build(directory: "build", build: BUILD.last)
    path = File.join(@dir, "artifacts/scheme", directory)
    FileUtils.mkdir_p(path)
    data = { scheme: BUILD[0], version: BUILD[1], build_number: build, files: { dsym: "App.app.dSYM.zip" } }
    File.write(File.join(path, "manifest.json"), JSON.generate(data))
    File.join(path, "App.app.dSYM.zip").tap { |file| File.write(file, "symbols") }
  end

  def store(outcome)
    env = {
      "HOME" => @dir, "PATH" => "#{@dir}/bin:#{ENV["PATH"]}", "GITHUB_RUN_ID" => "1", "GITHUB_RUN_ATTEMPT" => "1",
      "BUILD_STORAGE_REPOSITORY" => "owner/builds", "BUILD_STORAGE_TOKEN" => "token",
    }
    _, status = Open3.capture2e(env, RbConfig.ruby, File.join(ROOT, "ci/store_build.rb"), outcome, *BUILD, "sha", chdir: @dir)
    status.success?
  end

  def uploaded
    path = File.join(@dir, "uploaded")
    File.exist?(path) ? File.readlines(path, chomp: true) : []
  end
end
