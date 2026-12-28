module App::Addable
  extend ActiveSupport::Concern

  class_methods do
    # 稼働中ならそのまま載せ、そうでなければ運用環境を用意する
    # 開発フォルダを移したものは、サービスの名前で見分けて、前の記録を引き継ぐ
    def add(source, name:)
      # 記録を作ると、追加の途中のもの（作りかけ）と見分けられなくなるので、先に調べる
      live = source.live?

      # 前の追加がまだ進んでいれば、記録の変更も取り消す
      transaction do
        (find_by(source_path: source.path.to_s) || find_or_initialize_by(service: source.service)).tap do |app|
          app.update!(name: name, service: source.service, source_path: source.path.to_s, procedure: source.procedure)

          if live
            app.operations.perform("add") { app.added }
          else
            app.set_up source
          end
        end
      end
    end
  end

  def set_up(source)
    if custom?
      operations.launch "add", Command.find!("mise"), "exec", "--", "bin/setup-live", chdir: source_path
    else
      operations.launch "add", "script/setup-standard", source_path, source.branch, default_live_path, service,
        source.port, Command.find!("mise"), port: source.port
    end
  end

  def added?
    added_at.present?
  end

  def added
    update! added_at: Time.current unless added?
  end
end
