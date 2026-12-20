require "minitest/autorun"
require "tmpdir"
require_relative "../sanitize"

class SanitizeTest < Minitest::Test
  def test_secrets_are_hidden_also_line_by_line
    key = "-----BEGIN PRIVATE KEY-----\nMIGTAgEAMBMGByqG\nSM49AgEG\n-----END PRIVATE KEY-----\n"
    sanitizer = Sanitizer.new([key, "long-password", "long", ""])

    assert_equal "a *** b", sanitizer.clean("a MIGTAgEAMBMGByqG b")
    assert_equal "***", sanitizer.clean("long-password")
    assert_equal "a long build", sanitizer.clean("a long build")
  end

  def test_known_formats_are_hidden
    sanitizer = Sanitizer.new([])
    {
      "by person@example.com" => "by ***",
      "clone git@github.com:owner/private-repo.git" => "clone ***",
      "post https://hooks.slack.com/services/T0/B0/x" => "post ***",
      "https://user:pass@example.org/x" => "https://***example.org/x",
      "Authorization: Bearer abc.def" => "Authorization: Bearer ***",
      "jwt eyJhbGci.eyJpc3M.c2ln" => "jwt ***",
      "token github_pat_11AAA_bbb" => "token ***",
    }.each { |text, expected| assert_equal expected, sanitizer.clean(text) }
  end

  def test_ordinary_lines_stay_readable
    text = "Stepic/Sources/App.swift:12:3: error: cannot find 'x' in scope\n"
    assert_equal text, Sanitizer.new([]).clean(text)
    assert_equal "a?b", Sanitizer.new([]).clean("a\xFFb")
  end

  def test_log_can_not_send_commands_to_the_runner
    assert_equal ": :stop-commands::x", Sanitizer.new([]).clean("::stop-commands::x")
  end

  def test_values_of_encrypted_files_are_hidden
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p([File.join(root, "fastlane"), File.join(root, "StepicTests")])
      File.write(File.join(root, "fastlane/Appfile"), %(team_name("Person Name")\n))
      File.binwrite(File.join(root, "fastlane/Matchfile"), "\0GITCRYPT\0\"locked-value\"")
      Xcodeproj::Plist.write_to_path({ "a" => [{ "b" => "token-value" }], "url" => "https://stepik.org" },
                                     File.join(root, "StepicTests/TestInfo.plist"))
      sanitizer = Sanitizer.for_checkout(root, "MATCH_PASSWORD" => "match-password")

      assert_equal "*** *** *** https://stepik.org locked-value",
                   sanitizer.clean("Person Name token-value match-password https://stepik.org locked-value")
    end
  end

  # A secret that a workflow uses must be known to the sanitizer.
  def test_all_workflow_secrets_are_listed
    workflows = Dir[File.expand_path("../../.github/workflows/*.yml", __dir__)].map { |path| File.read(path) }.join
    names = workflows.scan(/secrets\.(\w+)/).flatten.uniq - ["GITHUB_TOKEN"]
    assert_empty names - Sanitizer::SECRETS
  end
end
