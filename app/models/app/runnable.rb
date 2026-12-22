module App::Runnable
  extend ActiveSupport::Concern

  included do
    delegate :status, :running?, :booting?, :healthy?, :port, to: :unit
  end

  def start
    operations.perform("start") { unit.start }
  end

  def stop
    raise Command::Failed, "genkan 自身は停止できません" unless stoppable?

    operations.perform("stop") { unit.stop }
  end

  # genkan 自身は、応答を返し終えてから再起動されるように、終わるのを待たない
  def restart
    operations.perform("restart") { unit.restart(wait: !own?) }
  end

  # genkan 自身を止めると、画面から起動し直せなくなる
  def stoppable?
    !own?
  end
end
