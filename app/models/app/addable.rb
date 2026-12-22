module App::Addable
  extend ActiveSupport::Concern

  class_methods do
    # 稼働中ならそのまま載せ、そうでなければ普段使い用の環境を用意する
    def add(source, name:)
      find_or_initialize_by(source_path: source.path.to_s).tap do |app|
        app.update!(name: name, service: source.service, procedure: source.procedure)

        if source.live?
          app.operations.perform("add") { app.added }
        else
          app.set_up source
        end
      end
    end
  end

  def set_up(source)
    if custom?
      operations.launch "add", Command.find("mise"), "exec", "--", "bin/setup-live", chdir: source_path
    else
      operations.launch "add", "script/setup-standard", source_path, source.branch, default_live_path, service,
        source.port, Command.find("mise")
    end
  end

  def added?
    added_at.present?
  end

  def added
    update! added_at: Time.current unless added?
  end
end
