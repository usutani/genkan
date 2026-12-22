class DailyBackupJob < ApplicationJob
  def perform
    App.back_up_daily
  end
end
