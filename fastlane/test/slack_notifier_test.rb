require "minitest/autorun"
require "socket"
require "tmpdir"
require_relative "../lib/slack_notifier"

# Sends real HTTP requests to a local server, never to Slack:
# bundle exec ruby fastlane/test/slack_notifier_test.rb
class SlackNotifierTest < Minitest::Test
  SECRET = "T000/B000/secret".freeze

  def setup
    @directory = Dir.mktmpdir
    @history = File.join(@directory, "artifacts/slack-history.json")
    @warnings = []
    @requests = []
  end

  def teardown
    @server&.close
    @thread&.kill
    FileUtils.rm_rf(@directory)
  end

  def test_message_has_build_details
    serve(200)
    assert_equal :sent, notify
    assert_empty @warnings

    body = JSON.parse(@requests.fetch(0))
    attachment = body.fetch("attachments").fetch(0)
    assert_equal "#ios-ci", body["channel"]
    refute body.key?("link_names")
    assert_equal "good", attachment["color"]
    assert_equal "*Build uploaded*\nVersion: 1.2 (3)", attachment["text"]
  end

  def test_mentions_and_links_are_plain_text
    serve(200)
    notify(fields: { "Lane" => "<!channel> <https://example.com|a> & b" })
    assert_includes @requests.fetch(0), "&lt;!channel&gt; &lt;https://example.com|a&gt; &amp; b"
  end

  def test_message_is_sent_once
    serve(200, 200)
    assert_equal :sent, notify
    assert_equal :duplicate, notify
    assert_equal :sent, notify(key: %w[uploaded other])
    assert_equal 2, @requests.size
  end

  def test_overlapping_calls_send_one_message
    serve(200, 200)
    results = Array.new(2) { Thread.new { notify(check_delay: 0.2) } }.map(&:value)
    assert_equal %i[duplicate sent], results.sort
    assert_equal 1, @requests.size
  end

  def test_rejected_message_can_be_sent_again
    serve(404, 200)
    assert_equal :failed, notify
    assert_match(/HTTP 404/, @warnings.fetch(0))
    assert_equal :sent, notify
  end

  def test_unavailable_server_does_not_raise
    serve
    @server.close
    @server = nil
    assert_equal :failed, notify
    assert_match(/no connection/, @warnings.fetch(0))
    assert_empty JSON.parse(File.read(@history))
  end

  # The message may have been delivered, so it is not repeated.
  def test_unclear_result_is_not_repeated
    [500, :close].each do |response|
      serve(response)
      assert_equal :failed, notify(key: [response])
      assert_equal :duplicate, notify(key: [response])
      @server.close
      @thread.kill
    end
    assert_equal 2, @requests.size
    assert_match(/HTTP 500/, @warnings.fetch(0))
  end

  def test_webhook_is_not_logged
    ["http://hooks.slack.com/#{SECRET}", "https:// #{SECRET}", SECRET].each do |url|
      notifier = SlackNotifier.new(history: @history, warning: ->(text) { @warnings << text }, env: { "SLACK_URL" => url })
      assert_equal :failed, notifier.notify(key: [url], title: "t", fields: {}, success: true)
    end
    serve(404, 500, :close)
    3.times { |number| notify(key: [number]) }

    assert_equal 6, @warnings.size
    refute_includes @warnings.join, SECRET
    refute_includes File.read(@history), SECRET
  end

  def test_unusable_history_does_not_raise
    serve(200)
    FileUtils.mkdir_p(File.dirname(@history))
    File.write(@history, "{")
    assert_equal :sent, notify

    File.write(File.join(@directory, "file"), "")
    @history = File.join(@directory, "file/history.json")
    assert_equal :failed, notify(key: ["other"])
  end

  def test_message_is_skipped_without_webhook
    notifier = SlackNotifier.new(history: @history, warning: ->(text) { @warnings << text }, env: {})
    assert_equal :skipped, notifier.notify(key: ["a"], title: "t", fields: {}, success: true)
    refute File.exist?(@history)
  end

  def test_workflow_url
    env = { "GITHUB_SERVER_URL" => "https://github.com", "GITHUB_REPOSITORY" => "StepicOrg/stepik-ios", "GITHUB_RUN_ID" => "12" }
    assert_equal "https://github.com/StepicOrg/stepik-ios/actions/runs/12", SlackNotifier.workflow_url(env)
    assert_nil SlackNotifier.workflow_url({})
    assert_nil SlackNotifier.workflow_url(env.merge("GITHUB_RUN_ID" => "12|<!channel>"))
  end

  private

  def notify(key: ["uploaded"], fields: { "Version" => "1.2 (3)", "Commit" => nil }, check_delay: nil)
    env = { "SLACK_URL" => "https://127.0.0.1:#{@port}/#{SECRET}" }
    notifier = SlackNotifier.new(history: @history, warning: ->(text) { @warnings << text }, env: env)
    # The local server has no TLS
    parse = notifier.method(:parse)
    notifier.define_singleton_method(:parse) { |url| URI.parse(parse.call(url).to_s.sub("https", "http")) }
    if check_delay
      # Widens the gap between reading the history and changing it
      read = notifier.method(:read_history)
      notifier.define_singleton_method(:read_history) { read.call.tap { sleep(check_delay) } }
    end
    notifier.notify(key: key, title: "Build uploaded", fields: fields, success: true)
  end

  # Answers with the statuses in turn, :close drops the connection.
  def serve(*statuses)
    @server = TCPServer.new("127.0.0.1", 0)
    @port = @server.addr[1]
    @thread = Thread.new(@server) do |server|
      statuses.each do |status|
        socket = server.accept
        length = 0
        while (line = socket.gets.to_s.chomp) != ""
          length = line[/\d+/].to_i if line.downcase.start_with?("content-length")
        end
        @requests << socket.read(length)
        socket.write("HTTP/1.1 #{status} Status\r\nContent-Length: 0\r\nConnection: close\r\n\r\n") unless status == :close
        socket.close
      end
    end
  end
end
