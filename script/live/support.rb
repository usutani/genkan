# script/ のスクリプトが共通で使う部品。Rails を読み込まずに動く。

require "fileutils"
require "json"
require "net/http"
require "open3"

$stdout.sync = true

module Live
  HEALTH_TIMEOUT_SECONDS = 60

  module_function

  def step(message)
    puts "== #{message}"
  end

  def run!(*command, chdir:, env: {})
    system(env, *command, chdir: chdir, exception: false) || abort("Error: failed: #{command.join(" ")}")
  end

  def capture(*command, chdir: Dir.home)
    output, status = Open3.capture2(*command, chdir: chdir, err: File::NULL)
    status.success? ? output.strip : ""
  rescue Errno::ENOENT
    ""
  end

  # 自作アプリの Ruby で動かすため、mise を通して実行する
  def rails_run!(mise, *command, live:, env: {})
    run! mise, "exec", "--", *command, chdir: live, env: rails_env(live).merge(env)
  end

  def rails_env(live)
    { "RAILS_ENV" => "production", "BUNDLE_GEMFILE" => File.join(live, "Gemfile"), "SECRET_KEY_BASE" => secret_key_base(live) }.compact
  end

  def build!(mise, live:)
    step "Installing gems"
    rails_run! mise, "bundle", "install", live: live

    step "Building assets"
    rails_run! mise, "bin/rails", "assets:precompile", live: live
  end

  def wait_until_healthy!(service, port)
    deadline = Time.now + HEALTH_TIMEOUT_SECONDS
    until healthy?(port)
      if Time.now > deadline
        puts capture("systemctl", "--user", "status", service, "--no-pager", "--lines=0")
        abort "Error: /up did not respond within #{HEALTH_TIMEOUT_SECONDS} seconds. See the log of #{service}."
      end
      sleep 1
    end
  end

  def healthy?(port)
    Net::HTTP.get_response(URI("http://127.0.0.1:#{port}/up")).is_a?(Net::HTTPSuccess)
  rescue SystemCallError, IOError, Timeout::Error
    false
  end

  # config.hosts が tailnet のホスト名を拒否していないかを確かめる。403 のときだけ拒否とみなす
  def warn_if_host_rejected(port)
    dns_name = JSON.parse(capture("tailscale", "status", "--self", "--json")).dig("Self", "DNSName").to_s.delete_suffix(".")
    return if dns_name.empty?

    request = Net::HTTP::Get.new("/", "Host" => "#{dns_name}:4#{port}", "X-Forwarded-Proto" => "https")
    if Net::HTTP.start("127.0.0.1", port) { |http| http.request(request) }.is_a?(Net::HTTPForbidden)
      puts "Warning: the app rejected the host #{dns_name}. Allow *.ts.net in config.hosts."
    end
  rescue JSON::ParserError, SystemCallError, IOError, Timeout::Error
    nil
  end

  def secrets_path(service)
    File.join(Dir.home, ".config/genkan/secrets/#{service}.env")
  end

  # config/master.key がないときだけ、genkan が作った値を使う
  def secret_key_base(live)
    path = secrets_path(File.basename(live).delete_suffix("-live"))
    File.read(path)[/\ASECRET_KEY_BASE=(\h+)/, 1] if File.exist?(path)
  end
end
