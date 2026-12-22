class FetchSourcesJob < ApplicationJob
  def perform
    App.fetch_all
  end
end
