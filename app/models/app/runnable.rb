module App::Runnable
  extend ActiveSupport::Concern

  included do
    delegate :status, :running?, :awaiting_restart?, :booting?, :healthy?, :port, to: :unit
  end

  def start
    operations.perform("start") { unit.start }
  end

  def stop
    raise Command::Failed, "genkan 自身は停止できません" unless stoppable?

    operations.perform("stop") { unit.stop }
  end

  # genkan 自身は、切り離して再起動する。genkan の中から行うと、systemctl も道連れに止まり、失敗と記録される
  def restart
    if own?
      operations.launch "restart", "script/restart", service
    else
      operations.perform("restart") { unit.restart }
    end
  end

  # genkan 自身を止めると、画面から起動し直せなくなる
  def stoppable?
    !own?
  end
end
