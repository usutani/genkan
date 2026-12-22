# genkan のプロセスから切り離した実行。
#
# systemd-run の一時的なユニットで動かす理由は2つ。
# - genkan の環境変数（DATABASE_PATH など）を引き継がせない。引き継ぐと、ほかの自作アプリの
#   bin/update-live が genkan の DB を対象にしてしまう。
# - genkan のサービスが再起動されても、道連れで止まらないようにする。
module Operation::Detached
  extend ActiveSupport::Concern

  # ユニットが動き始めるまでの間に、止まったと誤って判定しないための猶予
  GRACE_PERIOD = 10.seconds
  OUTPUT_LIMIT = 200.kilobytes

  included do
    after_destroy_commit { directory.rmtree if directory.exist? }
  end

  class_methods do
    # 出力と結果の置き場所。genkan の DB と同じフォルダに置く
    def directory
      Pathname(connection_db_config.database).expand_path(Rails.root).dirname.join("operations")
    end

    def settle_all
      processing.find_each(&:settle)
    end
  end

  def launch(*command, chdir:)
    raise Command::Failed, "mise が見つかりません" if command.any?(&:nil?)

    directory.mkpath
    Command.run! "systemd-run", "--user", "--collect", "--quiet", "--unit=#{unit_name}",
      "--working-directory=#{chdir}",
      "--setenv=PATH=#{path}",
      "--setenv=LANG=C.UTF-8", # ないと、Ruby が日本語のコミットを読めない
      "--property=StandardOutput=append:#{output_path}",
      "--property=StandardError=append:#{output_path}",
      "--", RbConfig.ruby, Rails.root.join("script/detached").to_s, status_path.to_s, *executable(command).map(&:to_s)
  rescue Command::Failed => error
    fail_with error.message
  end

  # 結果のファイルがあれば確定する。結果を残さずに止まっていたら（PC の電源が切れたなど）失敗にする
  def settle
    if processing?
      if status_path.file?
        status_path.read.to_i.zero? ? complete : fail_with("途中で失敗しました。出力を確かめてください")
      elsif started_at.before?(GRACE_PERIOD.ago) && !Unit.new(unit_name).busy? && !status_path.file?
        fail_with "途中で止まりました"
      end
    end
  end

  def output
    if output_path.file?
      output_path.open { |file| file.seek([ file.size - OUTPUT_LIMIT, 0 ].max) && file.read }.to_s.dup.force_encoding(Encoding::UTF_8).scrub
    end
  end

  private
    # script/ は genkan の Ruby で動かす
    def executable(command)
      command.first.to_s.start_with?("script/") ? [ RbConfig.ruby, Rails.root.join(command.first), *command.drop(1) ] : command
    end

    # 自作アプリの Ruby は mise が選ぶので、genkan の Ruby や gem の場所は渡さない
    def path
      [ File.dirname(Command.find("mise").to_s), File.dirname(Command.find("tailscale").to_s),
        File.join(Dir.home, ".local/bin"), "/usr/local/bin", "/usr/bin", "/bin" ].uniq.without(".").join(":")
    end

    def unit_name
      "genkan-operation-#{id}"
    end

    def directory
      self.class.directory.join(id.to_s)
    end

    def output_path
      directory.join("output.log")
    end

    def status_path
      directory.join("status")
    end
end
