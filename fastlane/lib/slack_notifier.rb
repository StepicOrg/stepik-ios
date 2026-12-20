require "digest"
require "fileutils"
require "json"
require "net/http"
require "time"
require "uri"

# Sends lane results to Slack. Never raises, because a lost message must not
# change the result of an upload. Kept free of fastlane actions, see
# bundle exec ruby fastlane/test/slack_notifier_test.rb
#
# The fastlane slack action is not used: it prints the error of the HTTP client,
# which may contain the webhook, and by default sends the commit author's email.
class SlackNotifier
  CHANNEL = "#ios-ci".freeze
  TIMEOUT = 10

  # Its message is safe for the log. Messages of other errors may contain the webhook.
  class Failure < StandardError; end

  # Slack has certainly not accepted the message, so the next run may send it.
  class Rejected < Failure; end

  # `history` is a file with the messages that were already sent.
  # `warning` receives texts for the log.
  def initialize(history:, warning:, env: ENV)
    @history = history
    @warning = warning
    @env = env
  end

  # Sends the message once for every `key`. `fields` without a value are left out.
  # Returns :sent, :skipped, :duplicate or :failed.
  def notify(key:, title:, fields:, success:)
    url = @env["SLACK_URL"].to_s.strip
    if url.empty?
      @warning.call("SLACK_URL is not set, skipping the Slack notification")
      return :skipped
    end

    id = Digest::SHA256.hexdigest(JSON.generate(key))
    # Recorded before sending: a lost message is better than a repeated one.
    unless reserve(id)
      @warning.call("The Slack notification was already sent or may have been sent, skipping it")
      return :duplicate
    end

    begin
      post(url, payload(title, fields, success))
    rescue Rejected
      release(id)
      raise
    end
    :sent
  rescue StandardError => e
    reason = e.is_a?(Failure) ? e.message : e.class.name
    @warning.call("The Slack notification was not confirmed: #{reason}. This does not change the result of the lane")
    :failed
  end

  # Link to the GitHub Actions run, nil outside of it.
  def self.workflow_url(env = ENV)
    server, repository, run = env.values_at("GITHUB_SERVER_URL", "GITHUB_REPOSITORY", "GITHUB_RUN_ID")
    return unless server.to_s.match?(%r{\Ahttps://[\w.-]+\z}) && repository.to_s.match?(%r{\A[\w.-]+/[\w.-]+\z})
    return unless run.to_s.match?(/\A\d+\z/)

    "#{server}/#{repository}/actions/runs/#{run}"
  end

  private

  def payload(title, fields, success)
    lines = fields.reject { |_, value| value.to_s.empty? }.map { |name, value| "#{name}: #{escape(value)}" }
    text = ["*#{escape(title)}*", *lines].join("\n")
    {
      channel: CHANNEL,
      username: "fastlane",
      attachments: [{ color: success ? "good" : "danger", fallback: escape(title), text: text, mrkdwn_in: ["text"] }],
    }
  end

  # Also turns mentions such as <!channel> into plain text.
  def escape(value)
    value.to_s.gsub("&", "&amp;").gsub("<", "&lt;").gsub(">", "&gt;")
  end

  def post(url, body)
    uri = parse(url)
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = uri.scheme == "https"
    http.open_timeout = http.read_timeout = http.write_timeout = TIMEOUT
    begin
      http.start
    rescue StandardError => e
      raise Rejected, "no connection (#{e.class.name})"
    end

    begin
      request = Net::HTTP::Post.new(uri.request_uri, "Content-Type" => "application/json")
      response = http.request(request, JSON.generate(body))
    ensure
      http.finish
    end
    return if response.is_a?(Net::HTTPSuccess)

    status = "HTTP #{response.code}"
    # After a server error the message may still appear in the channel.
    raise response.is_a?(Net::HTTPServerError) ? Failure : Rejected, status
  end

  def parse(url)
    uri = URI.parse(url)
    raise Rejected, "SLACK_URL must start with https://" unless uri.is_a?(URI::HTTPS) && uri.host

    uri
  rescue URI::InvalidURIError
    raise Rejected, "SLACK_URL is not a valid URL"
  end

  def read_history
    return {} unless File.file?(@history)

    data = JSON.parse(File.read(@history))
    data.is_a?(Hash) ? data : {}
  rescue JSON::ParserError
    @warning.call("#{File.basename(@history)} is damaged, starting a new one")
    {}
  end

  # Records the message. False when the history already has it.
  def reserve(id)
    with_lock do
      history = read_history
      next false if history.key?(id)

      write_history(history.merge(id => Time.now.utc.iso8601))
      true
    end
  end

  def release(id)
    with_lock { write_history(read_history.reject { |key, _| key == id }) }
  end

  # Lanes may run at the same time. The history file is replaced on every write,
  # so the lock needs its own file. It is never held while sending.
  def with_lock
    FileUtils.mkdir_p(File.dirname(@history))
    File.open("#{@history}.lock", File::RDWR | File::CREAT) do |file|
      file.flock(File::LOCK_EX)
      yield
    end
  end

  def write_history(data)
    File.write("#{@history}.tmp", JSON.pretty_generate(data) + "\n")
    File.rename("#{@history}.tmp", @history)
  end
end
