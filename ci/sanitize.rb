require "xcodeproj"

# Copies a log from stdin to stdout without secrets and personal data, because
# everyone can read the logs of a public repository. GitHub hides only exact
# values of secrets, this also hides parts of them and the contents of the
# git-crypt files:
#   some_command 2>&1 | ruby ci/sanitize.rb
class Sanitizer
  MASK = "***".freeze
  MINIMUM_LENGTH = 6

  SECRETS = %w[
    APPSTORE_ISSUER_ID APPSTORE_KEY APPSTORE_KEY_ID BUILD_STORAGE_REPOSITORY BUILD_STORAGE_TOKEN
    GIT_CRYPT_KEY KEYCHAIN_PASSWORD MATCH_GIT_PRIVATE_KEY MATCH_GIT_URL MATCH_KEYCHAIN_PASSWORD
    MATCH_PASSWORD SLACK_URL TESTFLIGHT_GROUP
  ].freeze
  RUBY_FILES = %w[fastlane/Appfile fastlane/Matchfile].freeze
  PLISTS = %w[Stepic/Auth-*.plist Stepic/Legacy/Model/Tokens/Tokens.plist StepicTests/TestInfo.plist].freeze
  # Ordinary words from the encrypted files. Hiding them would damage the log.
  PUBLIC_VALUES = /\A(Stepic\w*|stepik\w*|https?:\/\/[\w.-]*stepik\.org\/?)\z/i

  PATTERNS = [
    # Credentials in a URL go before emails, which look the same.
    %r{(?<=://)[^/\s:@]+:[^/\s@]+@},
    /[\w.+-]+@[\w-]+(\.[\w-]+)+(:[\w.\/-]+)?/,
    %r{https://hooks\.slack\.com/\S+},
    /\beyJ[\w-]+\.[\w-]+(\.[\w-]+)?/,
    /\b(gh[a-z]_|github_pat_)\w+/,
    /(?<=bearer )\S+/i,
    /(?<=basic )[A-Za-z0-9+\/=]{8,}/i,
  ].freeze

  def self.for_checkout(root, env = ENV)
    new(env.to_h.values_at(*SECRETS).compact + file_values(root))
  end

  def self.file_values(root)
    texts = RUBY_FILES.map { |name| File.join(root, name) }.select { |path| unlocked?(path) }
                      .flat_map { |path| File.read(path).scan(/"([^"]+)"|'([^']+)'/).flatten.compact }
    plists = PLISTS.flat_map { |name| Dir[File.join(root, name)] }.select { |path| unlocked?(path) }
                   .flat_map { |path| strings(Xcodeproj::Plist.read_from_path(path)) }
    (texts + plists).grep_v(PUBLIC_VALUES)
  end

  def self.unlocked?(path)
    File.file?(path) && !File.binread(path, 10).to_s.start_with?("\0GITCRYPT")
  end

  def self.strings(value)
    case value
    when Hash then value.values.flat_map { |item| strings(item) }
    when Array then value.flat_map { |item| strings(item) }
    when String then [value]
    else []
    end
  end

  def initialize(values)
    # A multiline secret may be printed line by line.
    values = values.flat_map { |value| value.lines.map(&:strip) }.select { |value| value.length >= MINIMUM_LENGTH }
    @values = Regexp.union(values.uniq.sort_by { |value| -value.length }) unless values.empty?
  end

  def clean(text)
    text = text.dup.force_encoding("UTF-8").scrub("?")
    text = text.gsub(@values, MASK) if @values
    # "::" at the start of a line would be a command for the runner.
    text = text.sub(/\A(\s*)::/, '\1: :')
    PATTERNS.reduce(text) { |result, pattern| result.gsub(pattern, MASK) }
  end
end

if $PROGRAM_NAME == __FILE__
  $stdout.sync = true
  sanitizer = Sanitizer.for_checkout(File.expand_path("..", __dir__))
  $stdin.each_line { |line| $stdout.write(sanitizer.clean(line)) }
end
