# genkan に追加した（または追加の途中の）自作アプリ。
class App < ApplicationRecord
  include Addable, Runnable, Upgradable, Backupable, Restorable, Pullable, Publishable, Positioned

  OWN_SERVICE = "genkan"

  has_many :operations, dependent: :destroy

  enum :procedure, %w[ standard custom ].index_by(&:itself)

  validates :name, presence: true

  scope :added, -> { where.not(added_at: nil) }
  # 玄関に出すもの。genkan 自身は、すでに開いているので出さない
  scope :visible, -> { where(hidden: false).where.not(service: OWN_SERVICE) }

  # systemd の状態をまとめて読み込んでおく
  def self.with_units
    all.to_a.tap do |apps|
      Unit.find_all(apps.map(&:service)).zip(apps) { |unit, app| app.unit = unit }
    end
  end

  attr_writer :unit

  def unit
    @unit ||= Unit.new(service)
  end

  def source
    @source_repository ||= Repository.new(source_path)
  end

  def live
    @live_repository ||= Repository.new(live_path)
  end

  def live_path
    unit.live_path || default_live_path
  end

  def default_live_path
    Pathname("#{source_path}-live")
  end

  # genkan 自身かどうか
  def own?
    service == OWN_SERVICE
  end

  def icon_path
    live_path.join("public/icon.png").then { it if it.file? }
  end

  def initial
    name.first.upcase
  end

  # 切り離した操作は、終わっていても、結果を確定するまでは実行中のまま残っている
  def busy?
    operations.processing.each(&:settle).any?(&:processing?)
  end
end
