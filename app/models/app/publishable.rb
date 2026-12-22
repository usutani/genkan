module App::Publishable
  extend ActiveSupport::Concern

  def publish
    raise Command::Failed, "genkan では公開できません" unless publishable?

    operations.perform("publish") { publication.create }
  end

  def unpublish
    raise Command::Failed, "genkan では公開していません" unless publishable? && published_by_genkan?

    operations.perform("unpublish") { publication.destroy }
  end

  # 標準手順では、サービスに公開の設定が最初から入っている。genkan 自身は bin/dev --tailscale で公開する
  def publishable?
    custom? && !own? && port.present?
  end

  def published_by_genkan?
    standard? || publication.exists?
  end

  def published?
    port.present? && Tailnet.ports.include?(Tailnet.port_for(port))
  end

  private
    def publication
      @publication ||= Publication.new(unit)
    end
end
