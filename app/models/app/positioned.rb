module App::Positioned
  extend ActiveSupport::Concern

  included do
    scope :ordered, -> { order(:position, :id) }

    before_validation :append_to_last, on: :create
  end

  # 管理に並ぶ中での順番。並ばない追加の途中のものは、後ろに回す
  def move_to(index)
    transaction do
      siblings = App.added.ordered.where.not(id: id).to_a
      siblings.insert index.to_i.clamp(0, siblings.size), self
      (siblings | App.ordered).each.with_index { |app, position| app.update_column :position, position }
    end
  end

  private
    def append_to_last
      self.position ||= (App.maximum(:position) || -1) + 1
    end
end
