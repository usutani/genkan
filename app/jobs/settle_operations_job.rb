class SettleOperationsJob < ApplicationJob
  def perform
    Operation.settle_all
  end
end
