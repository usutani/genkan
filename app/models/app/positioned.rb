module App::Positioned
  extend ActiveSupport::Concern

  included do
    scope :ordered, -> { order(:position, :id) }

    before_validation :append_to_last, on: :create
  end

  def move_to(index)
    transaction do
      siblings = App.ordered.where.not(id: id).to_a
      siblings.insert index.to_i.clamp(0, siblings.size), self
      siblings.each.with_index { |app, position| app.update_column :position, position }
    end
  end

  private
    def append_to_last
      self.position ||= (App.maximum(:position) || -1) + 1
    end
end
